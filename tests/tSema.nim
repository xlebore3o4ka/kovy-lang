import std/[os, sequtils, strutils, unittest]
import parser/[lexer, parser]
import errors
import ast
import types
import visitors/sema

const localePath =
  currentSourcePath().parentDir() / ".." / "src" / "error_locales" / "en.json"

type
  Analysis = object
    errors: seq[Error]
    formatted: seq[string]
    tree: Stmt

proc analyze(source: string): Analysis =
  let ctx = newErrorContext(localePath)
  let files = FileTracker()
  let lexer = newLexer(source, ctx, files.newFile("<test>", source))
  let parser = newParser(lexer, ctx)
  let tree = parser.parse()

  let sema = newSema(ctx, files)
  discard sema.visit(tree)
  sema.finalize()

  result.tree = tree
  result.errors = ctx.errors
  for error in ctx.errors:
    result.formatted.add ctx.formatError(files, error)

proc kinds(analysis: Analysis): seq[ErrorKind] =
  analysis.errors.mapIt(it.kind)

proc suggestion(analysis: Analysis): string =
  for error in analysis.errors:
    if error.kind == errUnknownSymbol and error.placeholders.len > 1:
      return error.placeholders[1]

suite "diagnostic formatting":
  test "formatted locations put line before column":
    let a = analyze("int x = missing\n")
    check a.formatted.len == 1
    check a.formatted[0].startsWith("<test>(1,9) [errUnknownSymbol]")

suite "array literals":
  test "infers the element type from the first element":
    let a = analyze("""
int[] p = [1, 2, 3]
""")
    check a.errors.len == 0
    let decl = Decl(Block(a.tree).stmts[0])
    let lit = ArrayLit(decl.getDeclValue("p"))
    check not lit.hasElemType
    check lit.elemType.kind == typeInt

  test "infers bool elements":
    let a = analyze("""
bool[] p = [true, false]
""")
    check a.errors.len == 0
    let decl = Decl(Block(a.tree).stmts[0])
    let lit = ArrayLit(decl.getDeclValue("p"))
    check lit.elemType.kind == typeBool

  test "uses the explicit element type":
    let a = analyze("""
int[] p = [1, 2] of int
""")
    check a.errors.len == 0
    let decl = Decl(Block(a.tree).stmts[0])
    let lit = ArrayLit(decl.getDeclValue("p"))
    check lit.hasElemType
    check lit.elemType.kind == typeInt

  test "empty literal with an explicit element type":
    let a = analyze("""
int[] p = [] of int
""")
    check a.errors.len == 0

  test "empty literal without an element type is rejected":
    let a = analyze("""
int[] p = []
""")
    check kinds(a) == @[errArrayTypeRequired]

  test "mismatched elements are rejected":
    let a = analyze("""
int[] p = [1, true]
""")
    check kinds(a) == @[errDoesNotFit]

  test "mismatched elements are rejected with an explicit type":
    let a = analyze("""
int[] p = [1, true] of int
""")
    check kinds(a) == @[errDoesNotFit]

  test "void element type is rejected":
    let a = analyze("""
int[] p = [] of void
""")
    check kinds(a) == @[errAllocVoid]

  test "void inferred from the first element is rejected":
    let a = analyze("""
void f():
  int x = 1
int[] p = [f()]
""")
    check kinds(a) == @[errAllocVoid]

  test "mutable elements are read as values":
    let a = analyze("""
int mut x = 1
int[] p = [x]
""")
    check a.errors.len == 0
    let decl = Decl(Block(a.tree).stmts[1])
    let lit = ArrayLit(decl.getDeclValue("p"))
    check lit.elemType.kind == typeInt

  test "literal inside a loop is rejected":
    let a = analyze("""
int mut i = 0
while i < 3:
  int[] p = [1, 2]
  i = i + 1
""")
    check kinds(a) == @[errAllocInLoop]

  test "literal inside a function declared in a loop is allowed":
    let a = analyze("""
int mut i = 0
while i < 3:
  void inner():
    int[] p = [1, 2]
  inner()
  i = i + 1
""")
    check a.errors.len == 0

suite "loop context":
  test "break inside a function declared in a loop is rejected":
    let a = analyze("""
int mut i = 0
while i < 3:
  void inner():
    break
  inner()
  i = i + 1
""")
    check a.errors.len == 1
    check a.errors[0].kind == errContextScope

suite "unknown symbol suggestions":
  test "suggests a close name from the current scope":
    let a = analyze("""
int counter = 1
int value = conter
""")
    check a.errors.len == 1
    check a.errors[0].kind == errUnknownSymbol
    check suggestion(a) == "counter"
    check "Perhaps you meant 'counter'?" in a.formatted[0]

  test "suggests names from outer scopes":
    let a = analyze("""
int counter = 1
int read():
  return conter
""")
    check suggestion(a) == "counter"

  test "prefers the closest visible name":
    let a = analyze("""
int value = 1
int f():
  int local = 2
  return valeu
""")
    check suggestion(a) == "value"

  test "suggests function names":
    let a = analyze("""
int add(int a):
  return a
int x = ad(1)
""")
    check suggestion(a) == "add"

  test "does not suggest a distant name":
    let a = analyze("""
int something = 1
int value = zzzzzz
""")
    check a.errors.len == 1
    check a.errors[0].kind == errUnknownSymbol
    check suggestion(a) == ""
    check "Perhaps" notin a.formatted[0]
suite "nominal types":
  test "a nominal type is distinct from its underlying type":
    let literal = analyze("""
type UserID = int
UserID x = 1
""")
    check literal.kinds == @[errDoesNotFit]

    let variable = analyze("""
type UserID = int
int i = 1
UserID x = i
""")
    check variable.kinds == @[errDoesNotFit]

  test "an explicit cast converts to and from a nominal type":
    let a = analyze("""
type UserID = int
UserID x = 1 as UserID
int i = x as int
""")
    check a.errors.len == 0

  test "a nested nominal type needs one cast per boundary":
    let direct = analyze("""
type A = int
type B = A
int i = 1
B b = i as B
""")
    check direct.kinds == @[errInvalidCast]

    let chained = analyze("""
type A = int
type B = A
int i = 1
A a = i as A
B b = a as B
""")
    check chained.errors.len == 0

  test "an alias is the target type":
    let a = analyze("""
type Flag as bool
Flag f = true
bool b = f
""")
    check a.errors.len == 0

  test "a nominal slice does not inherit slice members":
    let a = analyze("""
type S = int[]
S s
int n = s.len
""")
    check a.kinds == @[errUnknownField]

  test "a nominal slice needs an explicit cast before indexing":
    let a = analyze("""
type S = int[]
S s
int n = s[0]
""")
    check a.kinds == @[errSubscriptTarget]

suite "type name collisions":
  test "a type and a value cannot share a scope":
    let valueFirst = analyze("""
int X = 1
type X = int
""")
    check valueFirst.kinds == @[errRedeclaration]

    let typeFirst = analyze("""
type X = int
int X = 1
""")
    check typeFirst.kinds == @[errRedeclaration]

  test "a type and a function cannot share a scope":
    let functionFirst = analyze("""
int f():
  return 1
type f = int
""")
    check functionFirst.kinds == @[errRedeclaration]

    let typeFirst = analyze("""
type f = int
int f():
  return 1
""")
    check typeFirst.kinds == @[errRedeclaration]

  test "a nested scope may shadow a type name":
    let a = analyze("""
type X = int
int f():
  int X = 1
  return X
""")
    check a.errors.len == 0

suite "type declaration scope":
  test "a type declaration is rejected outside global scope":
    let inFunction = analyze("""
void run():
  type Local = int
""")
    check inFunction.kinds == @[errTypeOutsideGlobal]

    let inBranch = analyze("""
if true:
  type Local = int
""")
    check inBranch.kinds == @[errTypeOutsideGlobal]

    let inLoop = analyze("""
while true:
  type Local = int
""")
    check inLoop.kinds == @[errTypeOutsideGlobal]

suite "struct fields":
  test "fields are read through a nominal struct":
    let a = analyze("""
type Point:
  int x
  int y
Point p
int z = p.x
""")
    check a.errors.len == 0

  test "fields may be replaced through a mutable struct variable":
    let a = analyze("""
type Point:
  int x
  int y
Point mut p
p.x = 10
p.y = 20
""")
    check a.errors.len == 0

  test "fields are read-only through an immutable struct variable":
    let a = analyze("""
type Point:
  int x
Point p
p.x = 10
""")
    check a.kinds == @[errImmutableAssignment]

  test "unknown fields are rejected":
    let a = analyze("""
type Point:
  int x
Point p
int z = p.y
""")
    check a.kinds == @[errUnknownField]

  test "a nominal struct does not inherit fields":
    let a = analyze("""
type Point:
  int x
type Other = Point
Other o
int z = o.x
""")
    check a.kinds == @[errUnknownField]

  test "an alias exposes the target struct's fields":
    let a = analyze("""
type Point:
  int x
type Other as Point
Other o
int z = o.x
""")
    check a.errors.len == 0

  test "duplicate fields are rejected":
    let a = analyze("""
type Point:
  int x
  bool x
""")
    check errRedeclaration in a.kinds

  test "mut on a field is rejected":
    let a = analyze("""
type Point:
  int mut x
""")
    check a.kinds == @[errIllformedField]

  test "functions and nested types are rejected in a struct body":
    let functionField = analyze("""
type Point:
  int x()
""")
    check functionField.kinds == @[errIllformedField]

    let typeField = analyze("""
type Point:
  type Inner = int
""")
    check typeField.kinds == @[errIllformedField]

  test "slice fields can be replaced but not written through":
    let replace = analyze("""
type S:
  int[] data
S mut s
s.data = [1, 2]
""")
    check replace.errors.len == 0

    let writeThrough = analyze("""
type S:
  int[] data
S mut s
s.data[0] = 1
""")
    check writeThrough.kinds == @[errImmutableAssignment]

suite "field initializers":
  test "a constant initializer is accepted":
    let a = analyze("""
type Point:
  int x = 10 + 2
  bool flag = not false
""")
    check a.errors.len == 0

  test "a non-constant initializer is rejected":
    let a = analyze("""
type Point:
  int x = missing
""")
    check a.kinds == @[errNotCompileTimeValue]

  test "an initializer must fit the field type":
    let a = analyze("""
type Point:
  int x = true
""")
    check a.kinds == @[errDoesNotFit]

  test "an initializer is type-checked as an expression":
    let a = analyze("""
type Point:
  int x = 1 as bool
""")
    check a.kinds == @[errInvalidCast]

suite "casts":
  test "pointers may be cast to other pointer types":
    let a = analyze("""
int* p = alloc 1 of int
bool* q = p as bool*
""")
    check a.errors.len == 0

  test "slices may be cast when the element type matches":
    let a = analyze("""
int[] p = [1, 2]
int[] q = p as int[]
""")
    check a.errors.len == 0

  test "an unsafe primitive cast is rejected":
    let a = analyze("""
int x = 1
bool flag = x as bool
""")
    check a.kinds == @[errInvalidCast]

  test "slices with different element types cannot be cast":
    let a = analyze("""
int[] p = [1, 2]
bool[] q = p as bool[]
""")
    check a.kinds == @[errInvalidCast]

suite "nominal operations":
  test "a nominal pointer does not inherit dereference":
    let a = analyze("""
type P = int*
P p
int x = #p
""")
    check a.kinds == @[errDerefNonPointer]

  test "an alias pointer keeps dereference":
    let a = analyze("""
type P as int*
int* mut p = alloc 1 of int
P q = p
int x = #q
""")
    check a.errors.len == 0

  test "a void field is rejected":
    let a = analyze("""
type S:
  void value
""")
    check a.kinds == @[errNonConcreteType]

suite "recursive struct types":
  test "a self-reference through a pointer is accepted":
    let a = analyze("""
type User:
  User* next
  int value
User u
int v = u.value
""")
    check a.errors.len == 0

  test "a pointer self-reference is reachable through a dereference":
    let a = analyze("""
type User:
  User* next
  int value
User u
int v = (#u.next).value
""")
    check a.errors.len == 0

  test "a self-reference through a slice is accepted":
    let a = analyze("""
type User:
  User[] friends
""")
    check a.errors.len == 0

  test "a by-value self-reference is rejected":
    let a = analyze("""
type User:
  User id
""")
    check a.kinds == @[errRecursiveType]

  test "a failed declaration does not reserve its name":
    let a = analyze("""
type Broken:
  Unknown value
type Broken = int
""")
    check a.kinds == @[errTypeSyntax]

  test "a recursive pointer type starts a parameter group":
    let a = analyze("""
type User:
  User* next
void link(User mut a, User* b):
  a.next = b
""")
    check a.errors.len == 0

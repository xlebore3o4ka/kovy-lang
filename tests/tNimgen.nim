import std/[os, sequtils, strutils, unittest]
import parser/[lexer, parser]
import errors
import visitors/[sema, nimgen]

const localePath =
  currentSourcePath().parentDir() / ".." / "src" / "error_locales" / "en.json"

type
  Analysis = object
    errors: seq[Error]
    generated: string

proc analyze(source: string): Analysis =
  let ctx = newErrorContext(localePath)
  let files = FileTracker()
  let lexer = newLexer(source, ctx, files.newFile("<test>", source))
  let parser = newParser(lexer, ctx)
  let tree = parser.parse()

  let sema = newSema(ctx, files)
  discard sema.visit(tree)
  sema.finalize()

  result.errors = ctx.errors
  if result.errors.len == 0:
    result.generated = newNimgen(ctx).emit(tree)
    result.errors = ctx.errors

proc kinds(analysis: Analysis): seq[ErrorKind] =
  analysis.errors.mapIt(it.kind)

suite "nimgen type declarations":
  test "a nominal struct becomes a Nim object":
    let a = analyze("""
type Point:
  int x
  bool flag
""")
    check a.errors.len == 0
    check "type zcpoint = object" in a.generated
    check "x: int" in a.generated
    check "flag: bool" in a.generated

  test "a nominal scalar becomes an alias":
    let a = analyze("""
type UserID = int
UserID id = 1 as UserID
""")
    check a.errors.len == 0
    check "type zcuserzcizcd = int" in a.generated
    check "let id: zcuserzcizcd = cast[zcuserzcizcd](1)" in a.generated

  test "an as alias becomes an alias of the target":
    let a = analyze("""
type Flag as bool
Flag flag = true
""")
    check a.errors.len == 0
    check "type zcflag = bool" in a.generated

  test "a recursive pointer field becomes ptr Self":
    let a = analyze("""
type User:
  User* next
  int value
User u
""")
    check a.errors.len == 0
    check "type zcuser = object" in a.generated
    check "next: ptr zcuser" in a.generated
    check "value: int" in a.generated

  test "field names are encoded consistently":
    let a = analyze("""
type Item:
  int my_value
Item mut item
item.my_value = 1
""")
    check a.errors.len == 0
    check "myzuvalue: int" in a.generated
    check "(item).myzuvalue = 1" in a.generated

suite "nimgen casts":
  test "a nominal boundary emits cast":
    let a = analyze("""
type UserID = int
int raw = 1
UserID id = raw as UserID
""")
    check a.errors.len == 0
    check "cast[zcuserzcizcd](raw)" in a.generated

  test "a cast back to the underlying type emits cast":
    let a = analyze("""
type UserID = int
UserID id = 1 as UserID
int raw = id as int
""")
    check a.errors.len == 0
    check "cast[int](id)" in a.generated

  test "an alias cast is an identity":
    let a = analyze("""
type Flag as bool
bool value = true
Flag flag = value as Flag
""")
    check a.errors.len == 0
    check "let flag: bool = value" in a.generated
    check "cast[bool](value)" notin a.generated

  test "a cast to the same nominal type is an identity":
    let a = analyze("""
type UserID = int
UserID a = 1 as UserID
UserID b = a as UserID
""")
    check a.errors.len == 0
    check "let b: zcuserzcizcd = a" in a.generated

  test "a pointer cast emits the target pointer type":
    let a = analyze("""
int* p = alloc 1 of int
bool* q = p as bool*
""")
    check a.errors.len == 0
    check "cast[ptr bool](p)" in a.generated

suite "nimgen field defaults":
  test "constant defaults initialize an uninitialized struct":
    let a = analyze("""
type Point:
  int x = 7
  bool flag = true
Point mut point
""")
    check a.errors.len == 0
    check "var point: zcpoint = zcpoint(x: 7, flag: true)" in a.generated

  test "a source initializer is not replaced by defaults":
    let a = analyze("""
type Point:
  int x = 7
Point mut a
Point mut b
b = a
""")
    check a.errors.len == 0
    check "var a: zcpoint = zcpoint(x: 7)" in a.generated
    check "var b: zcpoint = zcpoint(x: 7)" in a.generated
    check "b = a" in a.generated

  test "nested struct defaults are applied recursively":
    let a = analyze("""
type Inner:
  int value = 5
type Outer:
  Inner inner
Outer outer
""")
    check a.errors.len == 0
    check "let outer: zcouter = zcouter(inner: zcinner(value: 5))" in
      a.generated

  test "a struct without defaults stays zero-initialized":
    let a = analyze("""
type Empty:
  int x
Empty value
""")
    check a.errors.len == 0
    check "var value: zcempty" in a.generated
    check "zcempty(" notin a.generated

  test "defaults may contain casts":
    let a = analyze("""
type Flag as bool
type Settings:
  Flag enabled = true as Flag
Settings settings
""")
    check a.errors.len == 0
    check "let settings: zcsettings = zcsettings(enabled: cast[bool](true))" in
      a.generated
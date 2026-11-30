import std/[os, sequtils, sets, tables, unittest]

import parser/[lexer, parser]
import errors
import ast
import types
import visitors/[sema, lifetime]

const localePath =
  currentSourcePath().parentDir() / ".." / "src" / "error_locales" / "en.json"

proc semaAnalyze(source: string): tuple[tree: Stmt, ctx: ErrorContext] =
  let ctx = newErrorContext(localePath)
  let files = FileTracker()
  let lexer = newLexer(source, ctx, files.newFile("<test>", source))
  let parser = newParser(lexer, ctx)
  let tree = parser.parse()

  let sema = newSema(ctx, files)
  discard sema.visit(tree)
  sema.finalize()
  result = (tree: tree, ctx: ctx)

proc analyzeLifetime(source: string): seq[ErrorKind] =
  let ctx = newErrorContext(localePath)
  let files = FileTracker()
  let lexer = newLexer(source, ctx, files.newFile("<test>", source))
  let tree = newParser(lexer, ctx).parse()
  let sema = newSema(ctx, files)
  discard sema.visit(tree)
  sema.finalize()
  if not ctx.hasErrors():
    analyzeLifetimes(tree, ctx)
  result = ctx.errors.mapIt(it.kind)

proc ownerTable(): Table[CellId, CellInfo] =
  result = initTable[CellId, CellInfo]()
  result[1] = CellInfo(owner: Owner(kind: okGlobal))
  result[2] = CellInfo(owner: Owner(kind: okFrame, frame: 5))
  result[3] = CellInfo(owner: Owner(kind: okCaller, fn: 7, index: 1))

suite "lifetime values":
  test "empty value is empty and known":
    let v = emptyValue()
    check v.isEmpty
    check not v.hasUnknown
    check not v.containsUnknown

  test "cell values and union accumulate cells":
    let a = cellValue(1)
    let b = cellValue(2)
    let v = union(a, b)
    check v.cells.len == 2
    check CellRef(kind: crCell, cell: 1) in v.cells
    check CellRef(kind: crCell, cell: 2) in v.cells
    check not v.isEmpty

  test "union is commutative for contents":
    let a = union(cellValue(3), funcParamValue(1, 0))
    let b = union(cellValue(4), funcParamValue(1, 0))
    check union(a, b) == union(b, a)
    check union(a, b).funcParams.len == 1

  test "unknown survives union":
    let v = union(unknownValue(), cellValue(1))
    check v.hasUnknown
    check v.cells.len == 1
    check not v.isEmpty

  test "add mutates the destination in place":
    var v = cellValue(1)
    v.add cellValue(2)
    check v.cells.len == 2

  test "cloneValue copies contents":
    let source = union(cellValue(1), unknownValue())
    let copy = cloneValue(source)
    check copy == source

suite "lifetime substitution":
  test "function parameters are replaced by arguments":
    let callee = 3
    let v = union(funcParamValue(callee, 0), funcParamValue(callee, 1))
    let result = substitute(v, callee,
                            @[cellValue(10), cellValue(11)], @[])
    check result.cells.len == 2
    check result.funcParams.len == 0
    check CellRef(kind: crCell, cell: 10) in result.cells
    check CellRef(kind: crCell, cell: 11) in result.cells

  test "caller contents are replaced by actual contents":
    let callee = 4
    let v = callerContentsValue(callee, 0)
    let result = substitute(v, callee, @[], @[cellValue(20)])
    check result.callerContents.len == 0
    check CellRef(kind: crCell, cell: 20) in result.cells

  test "symbols of other functions stay symbolic":
    let v = funcParamValue(9, 0)
    let result = substitute(v, 3, @[cellValue(1)], @[])
    check result.funcParams.len == 1
    check (fn: 9, index: 0) in result.funcParams

  test "a missing argument becomes unknown":
    let v = funcParamValue(3, 1)
    let result = substitute(v, 3, @[cellValue(1)], @[])
    check result.hasUnknown

suite "lifetime owners":
  test "owner kinds are reported":
    let cells = ownerTable()
    check ownerOf(CellRef(kind: crCell, cell: 1), cells).kind == okGlobal
    check ownerOf(CellRef(kind: crCell, cell: 2), cells).kind == okFrame
    check ownerOf(CellRef(kind: crCell, cell: 3), cells).kind == okCaller

  test "caller references are caller-owned":
    let cells = ownerTable()
    let callerRef = CellRef(kind: crCaller, fn: 7, index: 0)
    check ownerOf(callerRef, cells).kind == okCaller
    check ownerOf(callerRef, cells).fn == 7

  test "frame, caller and global predicates":
    let cells = ownerTable()
    check cellValue(1).containsFrame(cells) == false
    check cellValue(2).containsFrame(cells)
    check cellValue(3).containsCaller(cells)
    check not cellValue(2).containsCaller(cells)

  test "unknown cells are treated as dead frames":
    let cells = ownerTable()
    check cellValue(99).containsFrameNotIn(cells, initHashSet[FuncId]())

  test "live frames are accepted":
    let cells = ownerTable()
    var live = initHashSet[FuncId]()
    live.incl 5
    check not cellValue(2).containsFrameNotIn(cells, live)
    live.excl 5
    check cellValue(2).containsFrameNotIn(cells, live)

  test "captures participate in owner checks":
    var v = emptyValue()
    v.captures.incl CellRef(kind: crCell, cell: 2)
    check v.containsFrame(ownerTable())

suite "lifetime environments":
  test "new environments can be nested":
    let parent = newEnv()
    parent.defineVar("x", VarInfo(typ: newIntType(), loc: 1))
    let child = childEnv(parent)
    var found = false
    let info = lookupVar(child, "x", found)
    check found
    check info.loc == 1

  test "cloning an environment keeps cells independent":
    let env = newEnv()
    env.setCell(1, cellValue(1))
    let copy = cloneEnv(env)
    copy.setCell(2, cellValue(2))
    check 1 in env.cells
    check 2 notin env.cells
    check 2 in copy.cells

  test "cell lookup walks the parent chain":
    let parent = newEnv()
    parent.setCell(1, cellValue(3))
    let child = childEnv(parent)
    check child.getCell(1).cells.len == 1
    check child.getCell(99).isEmpty

  test "merging branches unions cell contents":
    let pre = newEnv()
    pre.setCell(1, emptyValue())
    let a = cloneEnv(pre)
    a.setCell(1, cellValue(10))
    let b = cloneEnv(pre)
    b.setCell(1, cellValue(11))
    let merged = mergeEnv(pre, a, b)
    check merged.getCell(1).cells.len == 2

  test "sameState compares cell contents only":
    let a = newEnv()
    a.setCell(1, cellValue(1))
    let b = cloneEnv(a)
    check sameState(a, b)
    b.setCell(1, cellValue(2))
    check not sameState(a, b)

suite "lifetime types":
  test "pointer and function types are references":
    check isPointerType(newPtrType(newIntType()))
    check isFuncType(newFuncType(newVoidType(), @[]))
    check isReferenceType(newPtrType(newIntType()))
    check not isReferenceType(newIntType())
    check isMutableType(newMutableType(newIntType()))

  test "one mutable wrapper is stripped":
    check isPointerType(newMutableType(newPtrType(newIntType())))
    check pointee(newMutableType(newPtrType(newIntType()))).toStr == "int"

  test "function declaration type keeps argument and return types":
    let tree = semaAnalyze("""
int add(int a, bool mut b):
  return a
""").tree
    let decl = FuncDecl(Block(tree).stmts[0])
    let typ = functionType(decl)
    check typ.funcReturnType[].toStr == "int"
    check typ.funcArgTypes.len == 2
    check typ.funcArgTypes[0].toStr == "int"
    check typ.funcArgTypes[1].toStr == "mutable[bool]"

suite "resolved expression types":
  test "binary expressions record their type":
    let analyzed = semaAnalyze("""
int x = 1 + 2
""")
    check analyzed.ctx.errors.len == 0
    let decl = Decl(Block(analyzed.tree).stmts[0])
    let value = decl.getDeclValue("x")
    check value.resolvedTypeSet
    check value.resolvedType.kind == typeInt

  test "symbols and calls record their types":
    let analyzed = semaAnalyze("""
int add(int a, int b):
  return a + b
int x = add(1, 2)
""")
    check analyzed.ctx.errors.len == 0
    let decl = Decl(Block(analyzed.tree).stmts[1])
    let call = Call(decl.getDeclValue("x"))
    check call.resolvedTypeSet
    check call.resolvedType.kind == typeInt
    check call.value.resolvedTypeSet
    check call.value.resolvedType.kind == typeFunc
suite "lifetime analysis returns":
  test "returning stack allocation is rejected":
    check analyzeLifetime("""
int* f():
  return alloc 1 of int
""") == @[errReturnLocalPointer]

  test "returning a local allocation is rejected":
    check analyzeLifetime("""
int* f():
  int* a = alloc 4 of int
  return a
""") == @[errReturnLocalPointer]

  test "returning an array literal is rejected":
    check analyzeLifetime("""
int[] f():
  return [1, 2, 3]
""") == @[errReturnLocalPointer]

  test "returning the address of a local is rejected":
    check analyzeLifetime("""
int* f():
  int mut x = 1
  return addr x
""") == @[errReturnLocalPointer]

  test "returning the address of a global is accepted":
    check analyzeLifetime("""
int mut g = 0
int* f():
  return addr g
""").len == 0

  test "returning a caller pointer is accepted":
    check analyzeLifetime("""
int* f(int* mut p):
  return p
""").len == 0

  test "returning a value read through a local pointer is accepted":
    check analyzeLifetime("""
int f():
  int mut x = 1
  int* mut p = addr x
  return #p
""").len == 0

suite "lifetime analysis stores":
  test "storing the address of a local into a global is rejected":
    check analyzeLifetime("""
int* mut g = alloc 1 of int
void f():
  int mut x = 1
  g = addr x
""") == @[errStoreLocalPointer]

  test "storing a local function pointer allocation into a global is rejected":
    check analyzeLifetime("""
void()* mut g = alloc 1 of void()
void f():
  void()* mut p = alloc 1 of void()
  g = p
""") == @[errStoreLocalPointer]

  test "storing a non-reference local value into a global is accepted":
    check analyzeLifetime("""
int mut g = 0
void f():
  int x = 1
  g = x
""").len == 0

suite "lifetime analysis calls":
  test "a callee that stores its argument into a global rejects a local argument":
    check analyzeLifetime("""
int* mut g = alloc 1 of int
void keep(int* mut p):
  g = p
void f():
  int mut x = 1
  int* mut q = addr x
  keep(q)
""") == @[errArgLifetimeEscape]

  test "a callee that only writes through its argument accepts a local argument":
    check analyzeLifetime("""
void set(int* mut p):
  #p = 3
void f():
  int mut x = 0
  int* mut q = addr x
  set(q)
""").len == 0

  test "a callee that stores a caller pointer into a global is accepted":
    check analyzeLifetime("""
int* mut g = alloc 1 of int
void keep(int* mut p):
  g = p
void f(int* mut caller):
  keep(caller)
""").len == 0

  test "storing a local pointer through a caller pointer is accepted":
    check analyzeLifetime("""
void save(int* mut dst, int* mut src):
  dst = src
void f():
  int mut x = 1
  int* mut target = alloc 1 of int
  int* mut source = addr x
  save(target, source)
""").len == 0

suite "lifetime analysis closures":
  test "a nested function cannot return a captured local address":
    check analyzeLifetime("""
int* f():
  int mut x = 1
  int* inner():
    return addr x
  return inner()
""") == @[errReturnLocalPointer]

  test "a nested function can return a captured value":
    check analyzeLifetime("""
int f():
  int mut x = 1
  int inner():
    return x
  return inner()
""").len == 0

suite "lifetime analysis function pointers":
  test "returning an allocated function pointer is rejected":
    check analyzeLifetime("""
void()* f():
  return alloc 1 of void()
""") == @[errReturnLocalPointer]

  test "a dispatcher that calls a safe function accepts a local argument":
    check analyzeLifetime("""
void b(int* mut p):
  #p = 1
void(mut int*)* mut dispatch = alloc 1 of void(mut int*)
void call(int* mut p):
  (#dispatch)(p)
void f():
  int mut x = 1
  int* mut q = addr x
  #dispatch = b
  call(q)
""").len == 0

  test "a dispatcher that calls an escaping function rejects a local argument":
    check analyzeLifetime("""
int* mut g = alloc 1 of int
void a(int* mut p):
  g = p
void(mut int*)* mut dispatch = alloc 1 of void(mut int*)
void call(int* mut p):
  (#dispatch)(p)
void f():
  int mut x = 1
  int* mut q = addr x
  #dispatch = a
  call(q)
""") == @[errArgLifetimeEscape]

  test "an unknown dispatcher rejects a local argument":
    check analyzeLifetime("""
int* mut g = alloc 1 of int
void a(int* mut p):
  g = p
void(mut int*)* mut dispatch = alloc 1 of void(mut int*)
void call(int* mut p):
  (#dispatch)(p)
void f():
  int mut x = 1
  int* mut q = addr x
  call(q)
""") == @[errArgLifetimeEscape]

suite "lifetime analysis unknown provenance":
  test "returning the contents of an uninitialized pointer is rejected":
    check analyzeLifetime("""
int* f():
  int** mut pp = alloc 1 of int*
  return #pp
""") == @[errUnknownLifetime]

suite "lifetime analysis non-reference values":
  test "reading an int through pointer arithmetic is not a lifetime error":
    check analyzeLifetime("""
int** mut board = alloc 2 of int*
#board = alloc 2 of int
#(board + 1) = alloc 2 of int
int get(int x):
  return #(#(board + 0) + x)
""").len == 0

  test "storing an unknown scalar into a global is rejected":
    check analyzeLifetime("""
int mut g = 0
void f():
  int** mut pp = alloc 1 of int*
  g = #(#pp + 0)
""") == @[errUnknownLifetime]

  test "reading an unknown scalar into a local is accepted":
    check analyzeLifetime("""
int f():
  int** mut pp = alloc 1 of int*
  int v = #(#pp + 0)
  return v
""").len == 0

suite "lifetime analysis pointer laundering":
  test "pointer difference cannot launder a local address":
    check analyzeLifetime("""
int* launder(int* base):
  int mut local = 99
  int diff = addr local - base
  return base + diff
""") == @[errReturnLocalPointer]

  test "a helper returning a frame-derived offset cannot launder it":
    check analyzeLifetime("""
int offset(int* base):
  int mut local = 99
  return addr local - base
int* f(int* base):
  return base + offset(base)
""") == @[errReturnLocalPointer]

  test "stashing a frame-derived offset in a global is rejected":
    check analyzeLifetime("""
int mut saved = 0
void f():
  int mut local = 1
  int* mut base = alloc 1 of int
  saved = addr local - base
""") == @[errStoreLocalPointer]

  test "pointer difference of caller pointers is accepted":
    check analyzeLifetime("""
int diff(int* a, int* b):
  return a - b
int* f(int* a, int* b):
  return a + diff(a, b)
""").len == 0

suite "lifetime analysis nominal types":
  test "returning a local nominal slice is rejected":
    check analyzeLifetime("""
type S = int[]
int[] f():
  S s = [1, 2] as S
  return s as int[]
""") == @[errReturnLocalPointer]

  test "a cast preserves the provenance of a local slice":
    check analyzeLifetime("""
type S = int[]
int[] f(int[] p):
  S s = p as S
  return s as int[]
""").len == 0

  test "a struct with only scalar fields is not a reference":
    check analyzeLifetime("""
type S:
  int x
int f():
  S s
  return s.x
""").len == 0

  test "returning a slice stored in a local struct is rejected":
    check analyzeLifetime("""
type S:
  int[] data
int[] f():
  S mut s
  s.data = [1, 2]
  return s.data
""") == @[errReturnLocalPointer]

  test "storing a local slice into a global struct field is rejected":
    check analyzeLifetime("""
type S:
  int[] data
S mut g
void f():
  S mut s
  s.data = [1, 2]
  g.data = s.data
""") == @[errStoreLocalPointer]

  test "a pointer field from a caller is accepted":
    check analyzeLifetime("""
type S:
  int* p
int* f(int* p):
  S mut s
  s.p = p
  return s.p
""").len == 0

suite "lifetime analysis recursive types":
  test "a self-pointer parameter can be stored and returned":
    check analyzeLifetime("""
type User:
  User* next
User* f(User* p):
  User mut u
  u.next = p
  return u.next
""").len == 0

  test "an allocated self-pointer cannot escape":
    check analyzeLifetime("""
type User:
  User* next
User* f():
  User mut u
  u.next = alloc 1 of User
  return u.next
""") == @[errReturnLocalPointer]

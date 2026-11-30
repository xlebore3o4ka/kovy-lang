import std/[os, osproc, sequtils, strutils, unittest]

import parser/[lexer, parser]
import errors
import ast
import types
import visitors/[sema, nimgen, lifetime]
import cli/[build, frontend, targets]

const localePath =
  currentSourcePath().parentDir() / ".." / "src" / "error_locales" / "en.json"

type
  Analysis = object
    errors: seq[Error]
    generated: string
    tree: Stmt

proc check(source: string, runLifetime = true, runNimgen = true): Analysis =
  let ctx = newErrorContext(localePath)
  let files = FileTracker()
  let lexer = newLexer(source, ctx, files.newFile("<test>", source))
  let parser = newParser(lexer, ctx)
  let tree = parser.parse()

  let sema = newSema(ctx, files)
  discard sema.visit(tree)
  sema.finalize()

  if runLifetime and not ctx.hasErrors():
    analyzeLifetimes(tree, ctx)
  if runNimgen and not ctx.hasErrors():
    result.generated = newNimgen(ctx).emit(tree)

  result.tree = tree
  result.errors = ctx.errors

proc kinds(analysis: Analysis): seq[ErrorKind] =
  analysis.errors.mapIt(it.kind)

proc parseTypeString(typeSource: string): Type =
  let source = typeSource & " value"
  let ctx = newErrorContext(localePath)
  let files = FileTracker()
  let lexer = newLexer(source, ctx, files.newFile("<test>", source))
  let parser = newParser(lexer, ctx)
  let tree = parser.parse()
  check ctx.errors.len == 0
  check tree.kind == nkBlock
  check Block(tree).stmts.len == 1
  check Block(tree).stmts[0].kind == nkDecl
  result = Decl(Block(tree).stmts[0]).typ

proc compileAndRun(source: string): tuple[output: string, code: int] =
  let dir = getTempDir() / "kovy-slice-test"
  if dirExists(dir):
    removeDir(dir)
  createDir(dir)
  defer: removeDir(dir)

  let analysis = frontend.analyze(source, "main.kovy", localePath,
    syskovyPath = "./syskovy")
  check analysis.errors.len == 0

  let output = dir / "prog"
  discard buildBinary(analysis, output, resolveTarget("host", "", "", ""),
    false, false, "nim", "", false)
  let binary = if fileExists(output): output else: output & ".exe"
  check fileExists(binary)
  let run = execCmdEx(binary)
  result = (output: run.output, code: run.exitCode)

suite "slice types":
  test "slice syntax":
    let typ = parseTypeString("int[]")
    check typ.kind == typeSlice
    check typ.args.len == 1
    check typ.args[0].toStr == "int"
    check typ.toStr == "int[]"

  test "nested slice syntax":
    let typ = parseTypeString("int[][]")
    check typ.kind == typeSlice
    check typ.args[0].kind == typeSlice
    check typ.toStr == "int[][]"

  test "pointer to slice syntax":
    let typ = parseTypeString("int[]*")
    check typ.kind == typePtr
    check typ.args[0].kind == typeSlice
    check typ.args[0].args[0].toStr == "int"
    check typ.toStr == "int[]*"

  test "sameType compares slices exactly":
    check sameType(newSliceType(newIntType()), newSliceType(newIntType()))
    check not sameType(newSliceType(newIntType()), newSliceType(newBoolType()))
    check not sameType(newSliceType(newIntType()), newIntType())
    check not sameType(newSliceType(newIntType()), newPtrType(newIntType()))

  test "hash is stable for slices":
    check hash(newSliceType(newIntType())) ==
      hash(newSliceType(newIntType()))

suite "array literals become slices":
  test "a literal has slice type":
    let a = check("""
int[] p = [1, 2, 3]
""")
    check a.errors.len == 0
    let decl = Decl(Block(a.tree).stmts[0])
    check decl.getDeclValue("p").resolvedTypeSet
    check decl.getDeclValue("p").resolvedType.kind == typeSlice
    check decl.getDeclValue("p").resolvedType.args[0].kind == typeInt

  test "a literal is lowered to a slice":
    let a = check("""
int[] p = [1, 2]
""")
    check a.errors.len == 0
    check "kovyRuntime.kovySlice(kovyRuntime.kovyArrayLit(2, int, 1, 2), 2)" in
      a.generated

  test "a slice does not decay to a pointer":
    let a = check("""
int* p = [1, 2]
""")
    check kinds(a) == @[errDoesNotFit]

  test "a pointer is not a slice":
    let a = check("""
int* p = alloc 2 of int
int[] s = p
""")
    check kinds(a) == @[errDoesNotFit]

  test "a slice can be converted with data":
    let a = check("""
int[] s = [1, 2]
int* p = s.data
""")
    check a.errors.len == 0
    check "let p: ptr int = (s).data" in a.generated

  test "a pointer can be sliced":
    let a = check("""
int* p = alloc 2 of int
int[] s = p[0..2]
""")
    check a.errors.len == 0
    check "kovyRuntime.kovySliceRange(p, 0, 2)" in a.generated

suite "indexing":
  test "indexing a slice returns the element":
    let a = check("""
int[] s = [1, 2]
int x = s[0]
""")
    check a.errors.len == 0
    check "kovyRuntime.kovyIndex(s, 0)[]" in a.generated

  test "indexing a mutable slice can write":
    let a = check("""
int[] mut s = [1, 2]
s[0] = 5
""")
    check a.errors.len == 0
    check "kovyRuntime.kovyIndex(s, 0)[] = 5" in a.generated

  test "indexing an immutable slice cannot write":
    let a = check("""
int[] s = [1, 2]
s[0] = 5
""")
    check kinds(a) == @[errImmutableAssignment]

  test "indexing a pointer is rejected":
    let a = check("""
int* p = alloc 2 of int
int x = p[0]
""")
    check kinds(a) == @[errSubscriptTarget]

  test "pointer indexing is rejected even with a write":
    let a = check("""
int* mut p = alloc 2 of int
p[0] = 5
""")
    check kinds(a) == @[errSubscriptTarget]

  test "a non-int index is rejected":
    let a = check("""
int[] s = [1, 2]
int x = s[true]
""")
    check kinds(a) == @[errSubscriptType]

  test "indexing a non-slice is rejected":
    let a = check("""
int mut x = 1
int y = x[0]
""")
    check kinds(a) == @[errSubscriptTarget]

suite "fields":
  test "len is an int":
    let a = check("""
int[] s = [1, 2]
int n = s.len
""")
    check a.errors.len == 0
    check "let n: int = (s).len" in a.generated

  test "data is a pointer":
    let a = check("""
int[] s = [1, 2]
int* p = s.data
""")
    check a.errors.len == 0
    check "let p: ptr int = (s).data" in a.generated

  test "a writable slice permits writing through data":
    let a = check("""
int[] mut s = [1, 2]
#(s.data + 1) = 7
""")
    check a.errors.len == 0
    check "((s).data + 1)[] = 7" in a.generated

  test "an immutable slice does not permit writing through data":
    let a = check("""
int[] s = [1, 2]
#(s.data + 1) = 7
""")
    check kinds(a) == @[errImmutableAssignment]

  test "data is not assignable":
    let a = check("""
int[] mut s = [1, 2]
int* p = alloc 1 of int
s.data = p
""")
    check kinds(a) == @[errImmutableAssignment]

  test "len is not assignable":
    let a = check("""
int[] mut s = [1, 2]
s.len = 3
""")
    check kinds(a) == @[errImmutableAssignment]

  test "unknown fields are rejected":
    let a = check("""
int[] s = [1, 2]
int x = s.size
""")
    check kinds(a) == @[errUnknownField]

  test "fields on pointers are rejected":
    let a = check("""
int* p = alloc 1 of int
int n = p.len
""")
    check kinds(a) == @[errUnknownField]

suite "ranges":
  test "slicing a slice returns a slice":
    let a = check("""
int[] s = [1, 2, 3]
int[] t = s[1..3]
""")
    check a.errors.len == 0
    check "let t: kovyRuntime.KovySlice[int] = kovyRuntime.kovySliceRange(s, 1, 3)" in
      a.generated

  test "slicing a pointer returns a slice":
    let a = check("""
int* p = alloc 3 of int
int[] t = p[1..3]
""")
    check a.errors.len == 0
    check "kovySliceRange(p, 1, 3)" in a.generated

  test "range bounds must be ints":
    let a = check("""
int[] s = [1, 2]
int[] t = s[0..true]
""")
    check kinds(a) == @[errSubscriptType]

  test "slicing a non-slice is rejected":
    let a = check("""
int mut x = 1
int[] t = x[0..1]
""")
    check kinds(a) == @[errSubscriptTarget]

  test "a whole sub-slice is not assignable":
    let a = check("""
int[] mut s = [1, 2]
int[] t = [3, 4]
s[0..2] = t
""")
    check kinds(a) == @[errSliceAssignment]

  test "a whole pointer range is not assignable":
    let a = check("""
int* mut p = alloc 2 of int
int[] t = [3, 4]
p[0..2] = t
""")
    check kinds(a) == @[errSliceAssignment]

  test "a mutable slice variable can be rebound":
    let a = check("""
int[] mut s = [1, 2]
int[] t = [3, 4]
s = t
""")
    check a.errors.len == 0

  test "an immutable slice variable cannot be rebound":
    let a = check("""
int[] s = [1, 2]
int[] t = [3, 4]
s = t
""")
    check kinds(a) == @[errImmutableAssignment]

  test "an element of a sub-slice is writable":
    let a = check("""
int[] mut s = [1, 2, 3]
s[1..3][0] = 9
""")
    check a.errors.len == 0
    check "kovyRuntime.kovyIndex(kovyRuntime.kovySliceRange(s, 1, 3), 0)[] = 9" in
      a.generated

  test "an element of an immutable sub-slice is not writable":
    let a = check("""
int[] s = [1, 2, 3]
s[1..3][0] = 9
""")
    check kinds(a) == @[errImmutableAssignment]

suite "addr":
  test "addr of a mutable slice yields a pointer to a slice":
    let a = check("""
int[] mut s = [1, 2]
int[]* p = addr s
""")
    check a.errors.len == 0
    check "let p: ptr kovyRuntime.KovySlice[int] = addr (s)" in a.generated

  test "addr of an immutable slice is rejected":
    let a = check("""
int[] s = [1, 2]
int[]* p = addr s
""")
    check kinds(a) == @[errAddrFromImmutable]

suite "lifetime":
  test "returning a local slice is rejected":
    check check("""
int[] f():
  int[] s = [1, 2]
  return s
""").kinds == @[errReturnLocalPointer]

  test "returning a local array literal is rejected":
    check check("""
int[] f():
  return [1, 2]
""").kinds == @[errReturnLocalPointer]

  test "returning data of a local slice is rejected":
    check check("""
int* f():
  int[] s = [1, 2]
  return s.data
""").kinds == @[errReturnLocalPointer]

  test "storing a local slice into a global is rejected":
    check check("""
int[] mut g = [0]
void f():
  int[] s = [1, 2]
  g = s
""").kinds == @[errStoreLocalPointer]

  test "storing data of a local slice into a global is rejected":
    check check("""
int* mut g = alloc 1 of int
void f():
  int[] s = [1, 2]
  g = s.data
""").kinds == @[errStoreLocalPointer]

  test "returning a slice parameter is accepted":
    check check("""
int[] f(int[] s):
  return s
""").errors.len == 0

  test "returning a sub-slice of a parameter is accepted":
    check check("""
int[] f(int[] s):
  return s[0..s.len]
""").errors.len == 0

suite "runtime":
  test "indexing, lengths, and sub-slice writes run":
    let run = compileAndRun("""
int[] mut x = [1, 2, 3]
x[1] = 42
println(x[0])
println(x[1])
println(x.len)
int[] y = x[1..3]
println(y.len)
println(y[0])
x[1..3][0] = 9
println(x[1])
""")
    check run.code == 0
    check run.output.strip().splitLines() ==
      @["1", "42", "3", "2", "42", "9"]

  test "writing through data runs":
    let run = compileAndRun("""
int[] mut x = [1, 2]
#(x.data + 1) = 5
println(x[1])
""")
    check run.code == 0
    check run.output.strip() == "5"

  test "pointer ranges run":
    let run = compileAndRun("""
int mut v = 7
int* mut p = addr v
int[] s = p[0..1]
println(s.len)
println(s[0])
#(p[0..1].data + 0) = 8
println(v)
""")
    check run.code == 0
    check run.output.strip().splitLines() == @["1", "7", "8"]

  test "nested slices run":
    let run = compileAndRun("""
int[][] mut x = [[1, 2], [3, 4]]
println(x.len)
println(x[0].len)
println(x[1][0])
x[1][0] = 9
println(x[1][0])
int[] row = x[0]
println(row[1])
""")
    check run.code == 0
    check run.output.strip().splitLines() == @["2", "2", "3", "9", "2"]

  test "empty ranges are allowed":
    let run = compileAndRun("""
int[] x = [1, 2]
println(x[0..0].len)
println(x[2..2].len)
""")
    check run.code == 0
    check run.output.strip().splitLines() == @["0", "0"]

  test "out-of-bounds indexing raises IndexDefect":
    let run = compileAndRun("""
int[] x = [1, 2]
println(x[2])
""")
    check run.code != 0
    check "IndexDefect" in run.output

  test "a negative index raises IndexDefect":
    let run = compileAndRun("""
int[] x = [1, 2]
println(x[-1])
""")
    check run.code != 0
    check "IndexDefect" in run.output

  test "an out-of-bounds slice range raises RangeDefect":
    let run = compileAndRun("""
int[] x = [1, 2]
println(x[0..3].len)
""")
    check run.code != 0
    check "RangeDefect" in run.output

  test "a reversed slice range raises RangeDefect":
    let run = compileAndRun("""
int[] x = [1, 2]
println(x[2..1].len)
""")
    check run.code != 0
    check "RangeDefect" in run.output

  test "a negative pointer range raises RangeDefect":
    let run = compileAndRun("""
int mut v = 1
int* mut p = addr v
println(p[-1..0].len)
""")
    check run.code != 0
    check "RangeDefect" in run.output
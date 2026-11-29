import std/[os, sequtils, strutils, unittest]
import parser/[lexer, parser]
import errors
import ast
import visitors/[sema, nimgen]

const localePath =
  currentSourcePath().parentDir() / ".." / "src" / "error_locales" / "en.json"

type
  Analysis = object
    errors: seq[Error]
    tree: Stmt
    generated: string

proc parseOnly(source: string): Analysis =
  let ctx = newErrorContext(localePath)
  let files = FileTracker()
  let lexer = newLexer(source, ctx, files.newFile("<test>", source))
  result.tree = newParser(lexer, ctx).parse()
  result.errors = ctx.errors

proc analyze(source: string): Analysis =
  let ctx = newErrorContext(localePath)
  let files = FileTracker()
  let lexer = newLexer(source, ctx, files.newFile("<test>", source))
  let tree = newParser(lexer, ctx).parse()

  let sema = newSema(ctx, files)
  discard sema.visit(tree)
  sema.finalize()

  result.tree = tree
  result.errors = ctx.errors
  if result.errors.len == 0:
    result.generated = newNimgen(ctx).emit(tree)
    result.errors = ctx.errors

proc kinds(analysis: Analysis): seq[ErrorKind] =
  analysis.errors.mapIt(it.kind)

suite "layout inside groups":
  test "the multi-line nested array example parses":
    let a = parseOnly("""
int[] lines = [
    [0,0, 1,0, 2,0],
    [0,1, 1,1, 2,1],
    [0,2, 1,2, 2,2],
    [0,0, 0,1, 0,2],
    [1,0, 1,1, 1,2],
    [2,0, 2,1, 2,2],
    [0,0, 1,1, 2,2],
    [2,0, 1,1, 0,2]
  ]
""")
    check a.errors.len == 0

  test "a semantically valid multi-line nested array compiles":
    let a = analyze("""
int[][] lines = [
  [0, 0],
  [1, 1],
]
""")
    check a.errors.len == 0
    check "kovyRuntime.kovyArrayLit(2, kovyRuntime.KovySlice[int]" in a.generated

  test "multi-line call arguments":
    let a = analyze("""
int add(int a, int b):
  return a + b

int x = add(
  1,
  2,
)
""")
    check a.errors.len == 0

  test "multi-line function parameters":
    let a = analyze("""
int add(
  int a,
  int b,
):
  return a + b
""")
    check a.errors.len == 0

  test "multi-line grouped expression":
    let a = analyze("""
bool ok = (
  1 < 2 and
  2 < 3
)
""")
    check a.errors.len == 0

  test "closing bracket may outdent past a block":
    let a = analyze("""
if true:
  int[] p = [
    1,
    2
]
  int x = 1
""")
    check a.errors.len == 0

  test "newlines do not replace commas":
    let a = parseOnly("""
int[] p = [1
2]
""")
    check errSyntax in kinds(a)

  test "an explicit semicolon inside a group is still an EOS":
    let a = parseOnly("""
int[] p = [1; 2]
""")
    check errSyntax in kinds(a)

  test "comments and blank lines inside a group are trivia":
    let a = analyze("""
int[] p = [
  -- first

  1,
  -- second
  2,
]
""")
    check a.errors.len == 0

  test "tabs and spaces inside a group do not affect indentation":
    let a = analyze("int[] p = [\n\t1,\n    2\n  ]\nint x = 1\n")
    check a.errors.len == 0

  test "indentation outside groups is still checked":
    let a = parseOnly("""
int x = 1
  int y = 2
""")
    check errIndent in kinds(a)

  test "nested groups track depth independently":
    let a = analyze("""
int x = ((1 +
  2) *
  (3 +
  4))
""")
    check a.errors.len == 0
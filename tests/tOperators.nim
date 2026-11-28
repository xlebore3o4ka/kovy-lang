import std/[os, sequtils, strutils, unittest]
import parser/[lexer, parser, tokens]
import errors
import ast
import types
import visitors/[sema, nimgen]

const localePath =
  currentSourcePath().parentDir() / ".." / "src" / "error_locales" / "en.json"

type
  Analysis = object
    errors: seq[Error]
    tree: Stmt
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

  result.tree = tree
  result.errors = ctx.errors
  if result.errors.len == 0:
    result.generated = newNimgen(ctx).emit(tree)
    result.errors = ctx.errors

proc kinds(analysis: Analysis): seq[ErrorKind] =
  analysis.errors.mapIt(it.kind)

proc lex(source: string): seq[Token] =
  let ctx = newErrorContext(localePath)
  let files = FileTracker()
  let lexer = newLexer(source, ctx, files.newFile("<test>", source))
  while true:
    let token = lexer.nextTok()
    result.add token
    if token.kind == tkEOF:
      break

suite "modulo lexing":
  test "percent is a registered operator token":
    let tokens = lex("1 % 2")
    check tkPercent in tokens.mapIt(it.kind)

  test "percent binds without surrounding spaces":
    let tokens = lex("7%3")
    check tkPercent in tokens.mapIt(it.kind)

suite "modulo parsing":
  test "percent is a multiplicative binary operator":
    let a = analyze("int x = 7 % 3\n")
    check a.errors.len == 0
    let value = Decl(Block(a.tree).stmts[0]).getDeclValue("x")
    check value.kind == nkBinary
    check Binary(value).token.kind == tkPercent

  test "percent is left-associative with multiplication":
    let a = analyze("int x = 7 % 3 * 2\n")
    check a.errors.len == 0
    check "7 mod 3" in a.generated
    check "(7 mod 3) * 2" in a.generated

  test "percent binds tighter than addition":
    let a = analyze("int x = 10 - 10 % 3\n")
    check a.errors.len == 0
    check "10 - (10 mod 3)" in a.generated

  test "chained percent operations stay left-associative":
    let a = analyze("int x = 7 % 3 % 2\n")
    check a.errors.len == 0
    check "(7 mod 3) mod 2" in a.generated

suite "modulo typing":
  test "accepts integers and number literals":
    let a = analyze("""
int a = 7 % 3
int b = 7 % 3
int c = 7 % 3
""")
    check a.errors.len == 0

  test "rejects boolean operands":
    let a = analyze("int x = true % 2\n")
    check kinds(a) == @[errBinaryMismatch]

  test "rejects pointer operands":
    let a = analyze("""
int* p = alloc 1 of int
int x = p % 2
""")
    check kinds(a) == @[errBinaryMismatch]

  test "the result is an int":
    let ctx = newErrorContext(localePath)
    let files = FileTracker()
    let source = "int x = 7 % 3\n"
    let lexer = newLexer(source, ctx, files.newFile("<test>", source))
    let tree = newParser(lexer, ctx).parse()
    let sema = newSema(ctx, files)
    discard sema.visit(tree)
    check ctx.errors.len == 0
    let decl = Decl(Block(tree).stmts[0])
    check decl.typ.kind == typeInt
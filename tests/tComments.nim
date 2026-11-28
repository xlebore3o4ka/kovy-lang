import std/[os, strutils, unittest]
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

suite "line comments":
  test "an inline comment is ignored":
    let a = analyze("""
int x = 1 -- one
int y = 2
""")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 2
    check "one" notin a.generated

  test "a comment at end of file needs no newline":
    let a = analyze("int x = 1 -- done")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 1
    check "done" notin a.generated

  test "comment-only lines are ignored":
    let a = analyze("""
-- header

int x = 1
-- between declarations
int y = 2
""")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 2

  test "a comment-only file is empty":
    let a = analyze("-- nothing here\n")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 0

  test "indented comments do not change indentation":
    let a = analyze("""
if true:
  -- the first body line is a comment
  int x = 1
int y = 2
""")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 2

  test "comments can follow an indented statement":
    let a = analyze("""
if true:
  int x = 1 -- note
  int y = 2
""")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 1

  test "a comment marker does not need a following space":
    let a = analyze("int x = 1--without-space\n")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 1
    check "let x: int = 1" in a.generated

  test "comments do not cancel a pending statement separator":
    let a = analyze("""
int x = 1
-- comment between statements
int y = 2
""")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 2

  test "space-indented comments do not affect a tab-indented block":
    let a = analyze("if true:\n\tint x = 1\n  -- spaces in a tab file\n\tint y = 2\n")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 1

  test "tab-indented comments do not affect a space-indented block":
    let a = analyze("if true:\n  int x = 1\n\t-- tab in a space file\n  int y = 2\n")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 1

  test "deeper comment indentation is ignored":
    let a = analyze("""
if true:
  int x = 1
      -- deeply indented comment
  int y = 2
""")
    check a.errors.len == 0
    check Block(a.tree).stmts.len == 1
import std/[os, osproc, sequtils, strutils, unittest]

import parser/[lexer, parser]
import errors
import ast
import types
import builtins
import visitors/[sema, nimgen, lifetime]
import cli/[build, frontend, targets]

const localePath =
  currentSourcePath().parentDir() / ".." / "src" / "error_locales" / "en.json"

type
  Analysis = object
    errors: seq[Error]
    formatted: seq[string]
    generated: string
    tree: Stmt

proc analyzeSource(source: string, runLifetime = true,
                   runNimgen = true): Analysis =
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
  for error in ctx.errors:
    result.formatted.add ctx.formatError(files, error)

proc kinds(analysis: Analysis): seq[ErrorKind] =
  analysis.errors.mapIt(it.kind)

proc compileAndRun(source: string): tuple[output: string, code: int] =
  let dir = getTempDir() / "kovy-builtins-test"
  if dirExists(dir):
    removeDir(dir)
  createDir(dir)
  defer: removeDir(dir)

  let analysis = analyze(source, "main.kovy", localePath,
    syskovyPath = "./syskovy")
  check analysis.errors.len == 0

  let output = dir / "prog"
  discard buildBinary(analysis, output, resolveTarget("host", "", "", ""),
    false, false, "nim", "", false)
  let binary = if fileExists(output): output else: output & ".exe"
  check fileExists(binary)
  let run = execCmdEx(binary)
  result = (output: run.output, code: run.exitCode)

suite "builtin registry":
  test "defines the expected functions":
    validateBuiltins()
    check builtinCount() == 3
    check builtinName(1) == "println"
    check builtinRuntime(1) == "kovyPrintlnInt"
    check builtinName(2) == "println"
    check builtinRuntime(2) == "kovyPrintlnBool"
    check builtinName(3) == "assert"
    check builtinRuntime(3) == "kovyAssert"

  test "runtime names are recognisable":
    check isBuiltinRuntime("kovyPrintlnInt")
    check isBuiltinRuntime("kovyPrintlnBool")
    check isBuiltinRuntime("kovyAssert")
    check not isBuiltinRuntime("kovyAlloca")

  test "out-of-range ids are rejected":
    expect ValueError:
      discard builtinAt(0)
    expect ValueError:
      discard builtinAt(4)

suite "builtin sema and nimgen":
  test "println resolves by argument type":
    let a = analyzeSource("""
println(1)
println(true)
""")
    check a.errors.len == 0
    check "kovyRuntime.kovyPrintlnInt(1)" in a.generated
    check "kovyRuntime.kovyPrintlnBool(true)" in a.generated

  test "a bool expression selects the bool overload":
    let a = analyzeSource("println(1 == 1)\n")
    check a.errors.len == 0
    check "kovyRuntime.kovyPrintlnBool(1 == 1)" in a.generated

  test "assert lowers to the runtime":
    let a = analyzeSource("assert(true)\n")
    check a.errors.len == 0
    check "kovyRuntime.kovyAssert(true)" in a.generated

  test "no matching builtin reports existing overload diagnostics":
    let a = analyzeSource("println()\n")
    check errNoMatchingOverload in a.kinds
    check a.formatted.join("\n").contains("built-in void println(int)")
    check "file 0" notin a.formatted.join("\n")

  test "too many arguments report the overload set":
    let a = analyzeSource("println(1, 2)\n")
    check errNoMatchingOverload in a.kinds
    check "file 0" notin a.formatted.join("\n")

  test "a wrong assert argument is an argument mismatch":
    let a = analyzeSource("assert(1)\n")
    check errArgMismatch in a.kinds

  test "wrong arity for assert uses the callable path":
    let a = analyzeSource("assert()\n")
    check errWrongArity in a.kinds

  test "builtin names cannot be global variables":
    let a = analyzeSource("int println = 1\n")
    check errFuncRedefinition in a.kinds
    check "file 0" notin a.formatted.join("\n")

  test "user overloads with another signature are allowed":
    let a = analyzeSource("""
int println(int a, int b):
  return a + b

println(1, 2)
println(3)
""")
    check a.errors.len == 0
    check "printlnza1(1, 2)" in a.generated
    check "kovyRuntime.kovyPrintlnInt(3)" in a.generated

  test "local variables may shadow a builtin":
    let a = analyzeSource("""
void f():
  int mut println = 3
  println = println + 1

f()
""")
    check a.errors.len == 0
    check "kovyRuntime.kovyPrintln" notin a.generated
    check "proc fza1(" in a.generated

  test "builtins do not consume user overload ids":
    let a = analyzeSource("""
int add(int a, int b):
  return a + b

println(add(1, 2))
""")
    check a.errors.len == 0
    check "proc addza1(" in a.generated
    check "kovyRuntime.kovyPrintlnInt(addza1(1, 2))" in a.generated

  test "a user name matching a runtime name is escaped":
    let a = analyzeSource("int kovyprintlnint = 1\n")
    check a.errors.len == 0
    check "zkovyprintlnint" in a.generated

suite "first-class builtins":
  test "a builtin can be stored in a function value":
    let a = analyzeSource("""
void(int) f = println
f(1)
""")
    check a.errors.len == 0
    check "= kovyRuntime.kovyPrintlnInt" in a.generated
    check "f(1)" in a.generated

  test "the right overload is selected by the expected type":
    let a = analyzeSource("""
void(bool) f = println
f(false)
""")
    check a.errors.len == 0
    check "= kovyRuntime.kovyPrintlnBool" in a.generated

  test "first-class builtins are lifetime-neutral":
    let a = analyzeSource("""
void(int) f = println
f(1)
assert(true)
""")
    check a.errors.len == 0

suite "builtin runtime":
  test "println and assert run":
    let run = compileAndRun("""
println(1)
println(true)
assert(true)
""")
    check run.code == 0
    check run.output.strip().splitLines() == @["1", "true"]

  test "assert(false) writes to stderr and exits with 1":
    let run = compileAndRun("assert(false)\n")
    check run.code == 1
    check "assertion failed" in run.output
    check run.output.strip() == "assertion failed"
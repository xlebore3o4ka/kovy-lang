import parser/[lexer, tokens]
import errors
import std/[os]

let source = """
int* x = alloc 10 of int
int mut c
while c < 10:
  #(x + c) = c + 1
  c = c + 1
"""

let errCtx = newErrorContext(currentSourcePath().parentDir() / "error_locales" / "en.json")
let fileTracker = FileTracker()

let lex = newLexer(source, errCtx, fileTracker.newFile("<string>", source))

while lex.peekTok().kind != tkEOF:
  let t = lex.nextTok()
  if t.kind == tkIndent:
    stdout.write("(indent) ")
  elif t.kind == tkDedent:
    stdout.write("(dedent) ")
  elif t.kind in {tkLParen, tkRParen}:
    stdout.write("'", t.lexeme, "' ")
  else:
    stdout.write("(", t.lexeme, ") ")
  if t.kind in {tkEos, tkIndent, tkDedent}: echo ""

echo "(eof)"
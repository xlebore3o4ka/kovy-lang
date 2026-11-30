import std/[json, tables, os, strutils]

type
  ErrorPhase* = enum
    phaseUnknown = "unknown"
    phaseLexer = "lexer"
    phaseParser = "parser"
    phaseSema = "sema"
    phaseFinalize = "finalize"
    phaseLifetime = "lifetime"
    phaseNimgen = "nimgen"

  ErrorKind* = enum
    errUnknownCharacter, errSyntax, errTypeSyntax, errUnknownSymbol
    errIndent

    errExpressionExpected, errStatementExpected

    errDoesNotFit, errInvalidCast, errBinaryMismatch, errUnaryMismatch

    errRedeclaration, errImmutableAssignment, errSliceAssignment

    errContextScope

    errIllformedArgument, errIllformedField, errVoidReturnValue
    errReturnValueExpected

    errNotCallable, errWrongArity, errArgMismatch

    errReturnDanglingMutable
    errImmutableReturn
    errNotAllPathsReturn
    errUnreachableCode

    errForwardOutsideGlobal, errTypeOutsideGlobal, errFuncSignatureMismatch
    errFuncRedefinition, errUnresolvedForward
    errOverloadByReturnType, errAmbiguousCall, errNoMatchingOverload
    errAmbiguousFunctionReference
    errEmptyFunctionBody
    errDefaultForbidden
    errNotCompileTimeValue

    errAllocCount
    errAllocVoid
    errAllocInLoop
    errArrayTypeRequired
    errSubscriptTarget
    errSubscriptType
    errUnknownField
    errDerefNonPointer
    errAddrFromImmutable
    errNonConcreteType
    errRecursiveType

    errReturnLocalPointer
    errStoreLocalPointer
    errArgLifetimeEscape
    errUnknownLifetime

  Error* = object
    kind*: ErrorKind
    placeholders*: seq[string]
    length*: Natural
    col*: Positive = 1
    line*: Positive = 1
    file*: Natural
    phase*: ErrorPhase = phaseUnknown

  ErrorContext* = ref object
    errors*: seq[Error]
    placeholders*: Table[string, tuple[message: string, addinfo: string]]

  LocaleLoadError* = object of CatchableError

  FileTracker* = ref object
    nextFile: Natural
    interns: seq[string]
    lines: seq[seq[string]]

proc newFile*(ft: FileTracker, name: string, source: string): Natural =
  result = ft.nextFile
  ft.interns.add name
  ft.lines.add source.splitLines()
  ft.nextFile.inc()
  return

proc uninternFile*(ft: FileTracker, file: Natural): string =
  ft.interns[file]

proc fileLines*(ft: FileTracker, file: Natural): seq[string] =
  ft.lines[file]

proc newError*(kind: ErrorKind, file: Natural, line, col: Positive,
    length: Natural, placeholders: varargs[string, `$`]): Error =
  Error(kind: kind, placeholders: @placeholders, file: file, line: line, col: col, length: length)

proc newError*(kind: ErrorKind, file: Natural, line, col: Positive,
    length: Natural, placeholders: seq[string]): Error =
  Error(kind: kind, placeholders: placeholders, file: file, line: line, col: col, length: length)

proc newErrorContext*(jsonPath: string): ErrorContext =
  if fileExists(jsonPath):
    let jsonContent = readFile(jsonPath)
    let jsonData = parseJson(jsonContent)
    var placeholdersTable = initTable[string, tuple[message: string, addinfo: string]]()
    for key, value in jsonData.pairs:
      if value.kind != JObject:
        continue
      let message = value{"message"}
      if message == nil:
        continue
      let addinfo = value{"addinfo"}
      placeholdersTable[key] = (message: message.getStr,
                              addinfo: if addinfo == nil: "" else: addinfo.getStr)
    return ErrorContext(errors: @[], placeholders: placeholdersTable)

  else:
    raise newException(LocaleLoadError, "can't open file '" & jsonPath & "': No sush file or directory")

proc add*(ctx: ErrorContext, error: Error) =
  ctx.errors.add(error)

proc hasErrors*(ctx: ErrorContext): bool =
  ctx.errors.len > 0

proc formatPlaceholders(ctx: ErrorContext, ft: FileTracker, tmpl: string,
                      placeholders: seq[string]): string =
  result = ""
  var i = 0
  while i < tmpl.len:
    if tmpl[i] == '@':
      var j = i + 1
      var modifier = ""
      while j < tmpl.len and tmpl[j] notin Digits:
        modifier.add tmpl[j]
        inc j
      var idx = 0
      while j < tmpl.len and tmpl[j] in Digits:
        idx = idx * 10 + (ord(tmpl[j]) - ord('0'))
        inc j
      if idx < placeholders.len:
        let val = placeholders[idx]
        case modifier
        of "q": result.add "'" & val & "'"
        of "c": result.add "`" & val & "`"
        of "f": result.add ft.uninternFile(parseInt(val))
        else:   result.add val
      i = j
    else:
      result.add tmpl[i]
      inc i

proc formatMessage*(ctx: ErrorContext, ft: FileTracker, err: Error): string =
  ## Resolves the localized message for `err`, without any source-location
  ## decoration.
  let data = ctx.placeholders[$err.kind]
  ctx.formatPlaceholders(ft, data.message, err.placeholders)

proc hasAddinfo(err: Error): bool =
  # A "did you mean" suggestion is optional: there may be no close symbol.
  err.kind != errUnknownSymbol or
    (err.placeholders.len > 1 and err.placeholders[1].len > 0)

proc formatAddinfo*(ctx: ErrorContext, ft: FileTracker, err: Error): string =
  ## Resolves the localized addinfo for `err`, or returns an empty string when
  ## the locale has none or when the addinfo is an empty suggestion.
  let data = ctx.placeholders[$err.kind]
  if data.addinfo.len == 0 or not hasAddinfo(err):
    return ""
  ctx.formatPlaceholders(ft, data.addinfo, err.placeholders)

proc formatError*(ctx: ErrorContext, ft: FileTracker, err: Error): string =
  let path = ft.uninternFile(err.file)
  let lineText = if err.line - 1 < ft.fileLines(err.file).len: ft.fileLines(err.file)[err.line - 1] else: ""

  let marker = if err.length < 2: "^" else: "~"

  result.add path & "(" & $err.line & "," & $err.col & ") [" & $err.kind & "]\n"
  result.add "  |\n"
  result.add "  | " & lineText & "\n"
  result.add "  V " & " ".repeat(err.col - 1) & marker.repeat(err.length) & "\n"
  result.add ctx.formatMessage(ft, err) & "\n"
  let addinfo = ctx.formatAddinfo(ft, err)
  if addinfo.len > 0:
    result.add "  " & addinfo
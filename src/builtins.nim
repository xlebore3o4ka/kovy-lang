## Single source of truth for Kovy built-in functions.
##
## A built-in is visible in sema as an ordinary global overload and is lowered
## by nimgen to a call of the matching `kovyRuntime.<runtime>` procedure.  The
## lifetime analyzer seeds each built-in with an empty summary: built-ins never
## return references into the caller and never store reference arguments, so
## they are neutral for the escape analysis.
##
## Adding a built-in means adding one entry here, implementing the matching
## procedure in `src/syskovy.nim`, and documenting it in
## `docs/language/builtins.md`.  `scripts/check_docs.nim` verifies that every
## entry is documented.

import std/sets

import ast
import types
import parser/tokens

type
  BuiltinParam* = object
    name*: string
    typ*: Type
    mut*: bool

  BuiltinSpec* = object
    name*: string          ## Name visible to Kovy source.
    runtime*: string       ## Unique procedure name in `syskovy.nim`.
    returnType*: Type
    mutReturn*: bool
    params*: seq[BuiltinParam]

proc param*(name: string, typ: Type, mut = false): BuiltinParam =
  BuiltinParam(name: name, typ: typ, mut: mut)

proc newBuiltinSpec*(name, runtime: string, returnType: Type,
                     params: seq[BuiltinParam],
                     mutReturn = false): BuiltinSpec =
  BuiltinSpec(name: name, runtime: runtime, returnType: returnType,
              mutReturn: mutReturn, params: params)

let builtins* = @[
  newBuiltinSpec("println", "kovyPrintlnInt", newVoidType(),
    @[param("value", newIntType())]),
  newBuiltinSpec("println", "kovyPrintlnBool", newVoidType(),
    @[param("value", newBoolType())]),
  newBuiltinSpec("assert", "kovyAssert", newVoidType(),
    @[param("cond", newBoolType())]),
]

proc builtinCount*(): int =
  builtins.len

proc builtinAt*(id: int): BuiltinSpec =
  ## Built-in ids are 1-based; `0` means "not a built-in".
  if id < 1 or id > builtins.len:
    raise newException(ValueError, "unknown built-in id " & $id)
  builtins[id - 1]

proc builtinParamType*(p: BuiltinParam): Type =
  if p.mut: newMutableType(p.typ) else: p.typ

proc builtinFuncType*(spec: BuiltinSpec): Type =
  var argTypes: seq[Type]
  for p in spec.params:
    argTypes.add builtinParamType(p)
  let returnType =
    if spec.mutReturn: newMutableType(spec.returnType)
    else: spec.returnType
  newFuncType(returnType, argTypes)

proc syntheticToken(name: string): Token =
  # The file id stays 0 on purpose: the declaration does not come from a
  # source file.  Diagnostics special-case built-in overloads instead of
  # printing this synthetic location.
  Token(kind: tkIdent, lexeme: name, file: 0, line: 1, col: 1)

proc builtinDecl*(spec: BuiltinSpec): FuncDecl =
  ## A bodyless declaration used by sema and lifetime for a built-in.
  var args: seq[Decl]
  for p in spec.params:
    let token = syntheticToken(p.name)
    var decl = newDecl(token, p.typ, p.mut)
    decl.addDecl(token)
    args.add decl
  newFuncDecl(syntheticToken(spec.name), spec.returnType, spec.mutReturn,
              args, nil)

proc builtinName*(id: int): string =
  builtinAt(id).name

proc builtinRuntime*(id: int): string =
  builtinAt(id).runtime

proc isBuiltinRuntime*(runtime: string): bool =
  for spec in builtins:
    if spec.runtime == runtime:
      return true
  false

proc sameShape(a, b: BuiltinSpec): bool =
  if a.name != b.name or a.mutReturn != b.mutReturn:
    return false
  if not sameType(a.returnType, b.returnType):
    return false
  if a.params.len != b.params.len:
    return false
  for i in 0 ..< a.params.len:
    if a.params[i].mut != b.params[i].mut:
      return false
    if not sameType(a.params[i].typ, b.params[i].typ):
      return false
  true

proc validateBuiltins*() =
  ## Enforces the invariants the rest of the pipeline relies on: runtime names
  ## are unique (they become direct references to `syskovy.nim` procedures) and
  ## no two entries describe the same `(name, signature)` overload.
  var runtimes = initHashSet[string]()
  for spec in builtins:
    doAssert spec.name.len > 0, "built-in name must not be empty"
    doAssert spec.runtime.len > 0, "built-in runtime must not be empty"
    doAssert spec.runtime notin runtimes,
      "duplicate built-in runtime '" & spec.runtime & "'"
    runtimes.incl spec.runtime
  for i in 0 ..< builtins.len:
    for j in i + 1 ..< builtins.len:
      doAssert not sameShape(builtins[i], builtins[j]),
        "duplicate built-in overload '" & builtins[i].name & "'"
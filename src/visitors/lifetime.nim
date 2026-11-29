## Lifetime analysis for pointers and closures.
##
## The analysis is *sound* first: it may reject a safe program when the
## provenance of a reference cannot be proved, but it must not accept a
## dangling reference.  Concrete addresses are never modelled.  Instead, a
## pointer value is a set of abstract cells and every cell knows which frame
## owns it.
##
## The public API is `analyzeLifetimes`; the rest of this module is exported
## because the tests exercise the small, pure parts of the model directly.

import std/[sets, tables, hashes, sequtils, strutils]

import ../[ast, types, errors]

type
  FuncId* = int
  CellId* = int

  CellRefKind* = enum
    crCell
    crCaller

  ## A place a pointer may point to.  `crCell` is a concrete abstract cell;
  ## `crCaller` is memory owned by the caller of `func` and passed as
  ## parameter `index`.
  CellRef* = object
    case kind*: CellRefKind
    of crCell:
      cell*: CellId
    of crCaller:
      fn*: FuncId
      index*: int

  ## Abstract value.  A pointer uses `cells`; a function value uses `funcs`,
  ## `funcParams` and `captures`.  `callerContents` is the symbolic content of
  ## caller-owned memory, substituted at a call site.
  Value* = object
    cells*: HashSet[CellRef]
    funcs*: HashSet[FuncId]
    funcParams*: HashSet[tuple[fn: FuncId, index: int]]
    callerContents*: HashSet[tuple[fn: FuncId, index: int]]
    captures*: HashSet[CellRef]
    unknown*: bool

  OwnerKind* = enum
    okGlobal
    okFrame
    okCaller

  Owner* = object
    case kind*: OwnerKind
    of okGlobal:
      discard
    of okFrame:
      frame*: FuncId
    of okCaller:
      fn*: FuncId
      index*: int

  CellInfo* = object
    owner*: Owner

  VarInfo* = object
    typ*: Type
    loc*: CellId

  Env* = ref object
    parent*: Env
    vars*: Table[string, VarInfo]
    funcs*: Table[string, FuncId]
    cells*: Table[CellId, Value]

  FuncSummary* = object
    result*: Value
    ## Values the function may write into memory passed through parameter `i`.
    paramWrites*: seq[Value]
    ## The function may store argument `i` into global/unknown memory.
    argToGlobal*: seq[bool]
    ## The function may store argument `i` into caller-owned memory.
    argToCaller*: seq[bool]
    ## Writes to captured or global cells, keyed by cell id.
    cellWrites*: Table[CellId, Value]
    ## The result contains a dead frame or `Unknown`; call sites must not
    ## propagate it, otherwise a single root cause becomes a cascade.
    invalidResult*: bool

  FunctionInfo* = object
    id*: FuncId
    decl*: FuncDecl
    parent*: FuncId
    isGlobal*: bool
    captures*: HashSet[CellId]
    summary*: FuncSummary

  LifetimeAnalyzer* = ref object
    errors*: ErrorContext
    cellInfos*: Table[CellId, CellInfo]
    nextCell*: CellId
    functions*: Table[FuncId, FunctionInfo]
    byOverload*: Table[int, FuncId]
    byNode*: Table[pointer, FuncId]
    nextFunc*: FuncId
    globalEnv*: Env
    currentFunc*: FuncId
    currentSummary*: FuncSummary
    currentLiveFrames*: HashSet[FuncId]
    localCells*: HashSet[CellId]
    currentParamWrites*: seq[Value]
    checking*: bool

proc `==`*(a, b: CellRef): bool =
  if a.kind != b.kind:
    return false
  case a.kind
  of crCell:
    a.cell == b.cell
  of crCaller:
    a.fn == b.fn and a.index == b.index

proc hash*(r: CellRef): Hash =
  result = hash(ord(r.kind))
  case r.kind
  of crCell:
    result = result !& hash(r.cell)
  of crCaller:
    result = result !& hash(r.fn)
    result = result !& hash(r.index)
  result = !$result

proc `==`*(a, b: Value): bool =
  a.cells == b.cells and
    a.funcs == b.funcs and
    a.funcParams == b.funcParams and
    a.callerContents == b.callerContents and
    a.captures == b.captures and
    a.unknown == b.unknown

proc initValue(): Value =
  Value(cells: initHashSet[CellRef](),
        funcs: initHashSet[FuncId](),
        funcParams: initHashSet[tuple[fn: FuncId, index: int]](),
        callerContents: initHashSet[tuple[fn: FuncId, index: int]](),
        captures: initHashSet[CellRef]())

proc emptyValue*(): Value =
  initValue()

proc cellValue*(cell: CellId): Value =
  result = initValue()
  result.cells.incl CellRef(kind: crCell, cell: cell)

proc callerValue*(fn: FuncId, index: int): Value =
  result = initValue()
  result.cells.incl CellRef(kind: crCaller, fn: fn, index: index)

proc funcValue*(funcs: HashSet[FuncId]): Value =
  result = initValue()
  result.funcs = funcs

proc funcParamValue*(fn: FuncId, index: int): Value =
  result = initValue()
  result.funcParams.incl (fn: fn, index: index)

proc callerContentsValue*(fn: FuncId, index: int): Value =
  result = initValue()
  result.callerContents.incl (fn: fn, index: index)

proc unknownValue*(): Value =
  result = initValue()
  result.unknown = true

proc isEmpty*(v: Value): bool =
  v.cells.len == 0 and v.funcs.len == 0 and v.funcParams.len == 0 and
    v.callerContents.len == 0 and v.captures.len == 0 and not v.unknown

proc hasUnknown*(v: Value): bool =
  v.unknown

proc union*(a, b: Value): Value =
  result = initValue()
  result.cells = a.cells
  for x in b.cells:
    result.cells.incl x
  result.funcs = a.funcs
  for x in b.funcs:
    result.funcs.incl x
  result.funcParams = a.funcParams
  for x in b.funcParams:
    result.funcParams.incl x
  result.callerContents = a.callerContents
  for x in b.callerContents:
    result.callerContents.incl x
  result.captures = a.captures
  for x in b.captures:
    result.captures.incl x
  result.unknown = a.unknown or b.unknown

proc add*(dst: var Value, src: Value) =
  ## In-place union; useful while a summary grows.
  for x in src.cells:
    dst.cells.incl x
  for x in src.funcs:
    dst.funcs.incl x
  for x in src.funcParams:
    dst.funcParams.incl x
  for x in src.callerContents:
    dst.callerContents.incl x
  for x in src.captures:
    dst.captures.incl x
  dst.unknown = dst.unknown or src.unknown

proc isPointerType*(typ: Type): bool =
  ## True for `T*`, ignoring one outer `mut` wrapper.
  var t = typ
  if t.kind == typeMutable:
    t = t.args[0]
  t.kind == typePtr

proc isFuncType*(typ: Type): bool =
  var t = typ
  if t.kind == typeMutable:
    t = t.args[0]
  t.kind == typeFunc

proc isReferenceType*(typ: Type): bool =
  isPointerType(typ) or isFuncType(typ)

proc isMutableType*(typ: Type): bool =
  typ.kind == typeMutable

proc pointee*(typ: Type): Type =
  var t = typ
  if t.kind == typeMutable:
    t = t.args[0]
  if t.kind == typePtr:
    return t.args[0]
  Type()

proc ownerOf*(r: CellRef, cells: Table[CellId, CellInfo]): Owner =
  case r.kind
  of crCell:
    if r.cell in cells:
      cells[r.cell].owner
    else:
      Owner(kind: okFrame, frame: -1)  # unknown cell; caller treats as dead
  of crCaller:
    Owner(kind: okCaller, fn: r.fn, index: r.index)

proc isFrameOwned*(owner: Owner): bool =
  owner.kind == okFrame

proc isCallerOwned*(owner: Owner): bool =
  owner.kind == okCaller

proc isGlobalOwned*(owner: Owner): bool =
  owner.kind == okGlobal

proc valueOwners*(v: Value, cells: Table[CellId, CellInfo]): seq[Owner] =
  for r in v.cells:
    result.add ownerOf(r, cells)
  for r in v.captures:
    result.add ownerOf(r, cells)

proc containsFrame*(v: Value, cells: Table[CellId, CellInfo]): bool =
  for owner in valueOwners(v, cells):
    if owner.kind == okFrame:
      return true

proc containsCaller*(v: Value, cells: Table[CellId, CellInfo]): bool =
  for owner in valueOwners(v, cells):
    if owner.kind == okCaller:
      return true

proc containsFrameNotIn*(v: Value, cells: Table[CellId, CellInfo],
                         live: HashSet[FuncId]): bool =
  ## True when the value refers to a frame that is not live at this point.
  for owner in valueOwners(v, cells):
    if owner.kind == okFrame and owner.frame notin live:
      return true

proc containsUnknown*(v: Value): bool =
  v.unknown

proc cloneValue*(v: Value): Value =
  result = initValue()
  result.cells = v.cells
  result.funcs = v.funcs
  result.funcParams = v.funcParams
  result.callerContents = v.callerContents
  result.captures = v.captures
  result.unknown = v.unknown

proc substitute*(v: Value, callee: FuncId, args: seq[Value],
                 argContents: seq[Value]): Value =
  ## Replace symbols owned by `callee` with the actual call arguments.
  ## Symbols owned by an enclosing function stay symbolic and are substituted
  ## when that enclosing function is called.
  result = initValue()
  result.cells = v.cells
  result.funcs = v.funcs
  result.captures = v.captures
  result.unknown = v.unknown

  for item in v.funcParams:
    if item.fn == callee:
      if item.index >= 0 and item.index < args.len:
        result.add args[item.index]
      else:
        result.unknown = true
    else:
      result.funcParams.incl item

  for item in v.callerContents:
    if item.fn == callee:
      if item.index >= 0 and item.index < argContents.len:
        result.add argContents[item.index]
      else:
        result.unknown = true
    else:
      result.callerContents.incl item

proc newEnv*(parent: Env = nil): Env =
  result = Env(parent: parent,
               vars: initTable[string, VarInfo](),
               funcs: initTable[string, FuncId](),
               cells: initTable[CellId, Value]())
  if parent != nil:
    for cell, value in parent.cells:
      result.cells[cell] = value

proc copyTable[K, V](t: Table[K, V]): Table[K, V] =
  result = initTable[K, V]()
  for k, v in t:
    result[k] = v

proc cloneEnv*(env: Env): Env =
  result = Env(parent: env.parent,
               vars: copyTable(env.vars),
               funcs: copyTable(env.funcs),
               cells: copyTable(env.cells))

proc childEnv*(env: Env): Env =
  result = newEnv(env)
  result.parent = env

proc lookupVar*(env: Env, name: string, found: var bool): VarInfo =
  var current = env
  while current != nil:
    if name in current.vars:
      found = true
      return current.vars[name]
    current = current.parent
  found = false

proc lookupVar*(env: Env, name: string): VarInfo =
  var found = false
  result = lookupVar(env, name, found)

proc lookupFunc*(env: Env, name: string, found: var bool): FuncId =
  var current = env
  while current != nil:
    if name in current.funcs:
      found = true
      return current.funcs[name]
    current = current.parent
  found = false

proc lookupFunc*(env: Env, name: string): FuncId =
  var found = false
  result = lookupFunc(env, name, found)

proc defineVar*(env: Env, name: string, info: VarInfo) =
  env.vars[name] = info

proc defineFunc*(env: Env, name: string, id: FuncId) =
  env.funcs[name] = id

proc getCell*(env: Env, cell: CellId): Value =
  var current = env
  while current != nil:
    if cell in current.cells:
      return current.cells[cell]
    current = current.parent
  emptyValue()

proc setCell*(env: Env, cell: CellId, value: Value) =
  env.cells[cell] = value

proc cellTableEqual(a, b: Table[CellId, Value]): bool =
  if a.len != b.len:
    return false
  for k, v in a:
    if k notin b or b[k] != v:
      return false
  true

proc sameState*(a, b: Env): bool =
  ## Compare the mutable part of an environment.  Variables are static; only
  ## cell contents matter for loop convergence.
  cellTableEqual(a.cells, b.cells)

proc mergeInto*(dst: var Env, a, b: Env) =
  ## Merge two branch states.  Variables are taken from `a` when possible;
  ## cells are unioned.  `dst` must already be a clone of the pre-branch env.
  dst.vars = copyTable(a.vars)
  for name, info in b.vars:
    dst.vars[name] = info

  var allCells = initHashSet[CellId]()
  for cell in a.cells.keys:
    allCells.incl cell
  for cell in b.cells.keys:
    allCells.incl cell
  for cell in allCells:
    let av = if cell in a.cells: a.cells[cell] else: emptyValue()
    let bv = if cell in b.cells: b.cells[cell] else: emptyValue()
    dst.cells[cell] = union(av, bv)

proc mergeEnv*(pre, a, b: Env): Env =
  result = cloneEnv(pre)
  mergeInto(result, a, b)

proc functionType*(decl: FuncDecl): Type =
  var argTypes: seq[Type]
  for arg in decl.arguments:
    argTypes.add(if arg.mut: newMutableType(arg.typ) else: arg.typ)
  let returnType =
    if decl.mut: newMutableType(decl.returnType) else: decl.returnType
  newFuncType(returnType, argTypes)

## The analysis proper is added in the next stages.  Keeping the entry point
## here means the CLI can be wired once and the module can grow behind it.
proc analyzeLifetimes*(tree: Stmt, errors: ErrorContext) =
  discard tree
  discard errors
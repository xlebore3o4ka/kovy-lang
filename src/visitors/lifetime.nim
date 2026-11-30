## Lifetime analysis for pointers and closures.
##
## The analysis is *sound* first: it may reject a safe program when the
## provenance of a reference cannot be proved, but it must not accept a
## dangling reference.  Concrete addresses are never modelled.  Instead, a
## pointer value is a set of abstract cells and every cell knows which frame
## owns it.
##
## The public API is `analyzeLifetimes`; most of the model is exported because
## the tests exercise the small, pure parts directly.

import std/[algorithm, hashes, sets, tables]

import ../[ast, errors, types, builtins]
import ../parser/tokens

type
  FuncId* = int
  CellId* = int

  CellRefKind* = enum
    crCell
    crCaller

  ## A place a pointer may point to.  `crCell` is a concrete abstract cell;
  ## `crCaller` is memory owned by the caller of `fn` and passed as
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
    ## At least one pointer in this value has unknown provenance.
    unknown*: bool
    ## At least one function in this value is not known; call sites must use
    ## every function with a matching signature.
    funcsUnknown*: bool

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
    ## Heap memory created by `alloc` and array literals.  All elements share
    ## one abstract cell, so writes are joined instead of replaced.
    aggregate*: bool

  VarInfo* = object
    typ*: Type
    loc*: CellId

  Env* = ref object
    parent*: Env
    vars*: Table[string, VarInfo]
    funcs*: Table[string, FuncId]
    cells*: Table[CellId, Value]

  FuncSummary* = object
    ## Values the function may return.
    result*: Value
    ## Values the function may write into memory passed through parameter `i`.
    paramWrites*: seq[Value]
    ## Values the function may write into a cell outside its own frame:
    ## globals and captured ancestor cells.
    cellWrites*: Table[CellId, Value]
    ## The result refers to a frame or to an unknown cell.  Call sites suppress
    ## it so that one root cause does not become a cascade.
    invalidResult*: bool
    ## A write inside the function was already rejected.  Call sites must not
    ## replay it.
    invalidWrites*: bool

  FunctionInfo* = object
    id*: FuncId
    decl*: FuncDecl
    parent*: FuncId
    isGlobal*: bool
    builtinId*: int  # 0 = user function
    ## Cells captured from enclosing frames.  They make a closure a reference
    ## value whose lifetime must be checked like a pointer.
    captures*: HashSet[CellId]
    summary*: FuncSummary

  LifetimeAnalyzer* = ref object
    errors*: ErrorContext
    cellInfos*: Table[CellId, CellInfo]
    nextCell*: CellId
    functions*: Table[FuncId, FunctionInfo]
    byOverload*: Table[int, FuncId]
    byNode*: Table[pointer, FuncId]
    builtinFuncs*: Table[int, FuncId]
    globalVarInfos*: Table[string, VarInfo]
    globalVarOrder*: seq[string]
    globalFuncs*: Table[string, seq[FuncId]]
    varCells*: Table[pointer, Table[string, CellId]]
    nodeCells*: Table[pointer, CellId]
    seedTargets*: Table[CellId, CellId]
    currentFunc*: FuncId
    currentSummary*: FuncSummary
    checking*: bool
    nextFunc*: FuncId

const MaxSummaryIterations = 64

# Values

func `==`*(a, b: CellRef): bool
func hash*(r: CellRef): Hash

proc initValue(): Value =
  Value(cells: initHashSet[CellRef](),
        funcs: initHashSet[FuncId](),
        funcParams: initHashSet[tuple[fn: FuncId, index: int]](),
        callerContents: initHashSet[tuple[fn: FuncId, index: int]](),
        captures: initHashSet[CellRef]())

proc emptyValue*(): Value =
  initValue()

proc unknownValue*(): Value =
  result = initValue()
  result.unknown = true

proc funcsUnknownValue*(): Value =
  result = initValue()
  result.funcsUnknown = true

proc cellValue*(cell: CellId): Value =
  result = initValue()
  result.cells.incl CellRef(kind: crCell, cell: cell)

proc callerValue*(fn: FuncId, index: int): Value =
  result = initValue()
  result.cells.incl CellRef(kind: crCaller, fn: fn, index: index)

proc funcValue*(funcs: HashSet[FuncId]): Value =
  result = initValue()
  for id in funcs:
    result.funcs.incl id

proc funcParamValue*(fn: FuncId, index: int): Value =
  result = initValue()
  result.funcParams.incl (fn: fn, index: index)

proc callerContentsValue*(fn: FuncId, index: int): Value =
  result = initValue()
  result.callerContents.incl (fn: fn, index: index)

func `==`*(a, b: CellRef): bool =
  if a.kind != b.kind:
    return false
  case a.kind
  of crCell:
    a.cell == b.cell
  of crCaller:
    a.fn == b.fn and a.index == b.index

func hash*(r: CellRef): Hash =
  result = hash(ord(r.kind))
  case r.kind
  of crCell:
    result = result !& hash(r.cell)
  of crCaller:
    result = result !& hash(r.fn)
    result = result !& hash(r.index)
  result = !$result

func `==`*(a, b: Value): bool =
  a.cells == b.cells and
    a.funcs == b.funcs and
    a.funcParams == b.funcParams and
    a.callerContents == b.callerContents and
    a.captures == b.captures and
    a.unknown == b.unknown and
    a.funcsUnknown == b.funcsUnknown

proc isEmpty*(v: Value): bool =
  v.cells.len == 0 and v.funcs.len == 0 and v.funcParams.len == 0 and
    v.callerContents.len == 0 and v.captures.len == 0 and
    not v.unknown and not v.funcsUnknown

proc hasUnknown*(v: Value): bool =
  v.unknown

proc hasFuncsUnknown*(v: Value): bool =
  v.funcsUnknown

proc union*(a, b: Value): Value =
  result = initValue()
  for x in a.cells: result.cells.incl x
  for x in b.cells: result.cells.incl x
  for x in a.funcs: result.funcs.incl x
  for x in b.funcs: result.funcs.incl x
  for x in a.funcParams: result.funcParams.incl x
  for x in b.funcParams: result.funcParams.incl x
  for x in a.callerContents: result.callerContents.incl x
  for x in b.callerContents: result.callerContents.incl x
  for x in a.captures: result.captures.incl x
  for x in b.captures: result.captures.incl x
  result.unknown = a.unknown or b.unknown
  result.funcsUnknown = a.funcsUnknown or b.funcsUnknown

proc asPointerOffset*(v: Value): Value =
  ## Provenance contributed by an integer operand of pointer arithmetic.
  ## Values read from memory (`callerContents`) describe the pointee, not the
  ## identity of the pointer they are added to, so they are not mixed into the
  ## pointer's cell set.
  result = initValue()
  result.unknown = v.unknown
  result.funcsUnknown = v.funcsUnknown
  for x in v.cells: result.cells.incl x
  for x in v.funcs: result.funcs.incl x

proc add*(dst: var Value, src: Value) =
  ## In-place union; useful while a summary grows.
  for x in src.cells: dst.cells.incl x
  for x in src.funcs: dst.funcs.incl x
  for x in src.funcParams: dst.funcParams.incl x
  for x in src.callerContents: dst.callerContents.incl x
  for x in src.captures: dst.captures.incl x
  dst.unknown = dst.unknown or src.unknown
  dst.funcsUnknown = dst.funcsUnknown or src.funcsUnknown

proc cloneValue*(v: Value): Value =
  result = initValue()
  for x in v.cells: result.cells.incl x
  for x in v.funcs: result.funcs.incl x
  for x in v.funcParams: result.funcParams.incl x
  for x in v.callerContents: result.callerContents.incl x
  for x in v.captures: result.captures.incl x
  result.unknown = v.unknown
  result.funcsUnknown = v.funcsUnknown

proc substitute*(v: Value, callee: FuncId, args: seq[Value],
                 argContents: seq[Value]): Value =
  ## Replace symbols owned by `callee` with the actual call arguments.
  ## Symbols owned by an enclosing function stay symbolic and are substituted
  ## when that enclosing function is called.
  result = initValue()
  result.unknown = v.unknown
  result.funcsUnknown = v.funcsUnknown
  for x in v.funcs: result.funcs.incl x
  for x in v.captures: result.captures.incl x

  for r in v.cells:
    if r.kind == crCaller and r.fn == callee:
      if r.index >= 0 and r.index < args.len:
        result.add args[r.index]
      else:
        result.unknown = true
    else:
      result.cells.incl r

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

# Types

proc unwrapMutable*(typ: Type): Type =
  if typ.kind == typeMutable: typ.args[0] else: typ

proc unwrapNominal*(typ: Type): Type =
  ## Removes mutable and nominal wrappers for representation questions.  This
  ## is not a type conversion: sema still keeps nominal types distinct.
  result = unwrapMutable(typ)
  while result.kind == typeUser and result.args.len > 0:
    result = unwrapMutable(result.args[0])

proc isPointerType*(typ: Type): bool =
  unwrapNominal(typ).kind == typePtr

proc isSliceType*(typ: Type): bool =
  unwrapNominal(typ).kind == typeSlice

proc isFuncType*(typ: Type): bool =
  unwrapNominal(typ).kind == typeFunc

proc isReferenceType*(typ: Type): bool =
  let t = unwrapNominal(typ)
  case t.kind
  of typePtr, typeSlice, typeFunc:
    return true
  of typeStruct:
    for field in t.fields:
      if isReferenceType(field.typ):
        return true
    return false
  of typeUser:
    # A name-only self-reference placeholder could not be resolved here.  Be
    # conservative: it represents a recursive type, which can only be stored
    # behind indirection in a well-formed program.
    return true
  else:
    return false

proc isMutableType*(typ: Type): bool =
  typ.kind == typeMutable

proc pointee*(typ: Type): Type =
  let t = unwrapNominal(typ)
  if t.kind == typePtr:
    return t.args[0]
  Type()

proc elementType*(typ: Type): Type =
  ## Pointee of a pointer or element type of a slice.
  let t = unwrapNominal(typ)
  if t.kind in {typePtr, typeSlice}:
    return t.args[0]
  Type()

proc functionType*(decl: FuncDecl): Type =
  var argTypes: seq[Type]
  for arg in decl.arguments:
    argTypes.add(if arg.mut: newMutableType(arg.typ) else: arg.typ)
  let returnType =
    if decl.mut: newMutableType(decl.returnType) else: decl.returnType
  newFuncType(returnType, argTypes)

# Owners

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

proc containsFrameOf*(v: Value, cells: Table[CellId, CellInfo],
                      frame: FuncId): bool =
  for owner in valueOwners(v, cells):
    if owner.kind == okFrame and owner.frame == frame:
      return true

proc containsCaller*(v: Value, cells: Table[CellId, CellInfo]): bool =
  for owner in valueOwners(v, cells):
    if owner.kind == okCaller:
      return true

proc containsFrameNotIn*(v: Value, cells: Table[CellId, CellInfo],
                         live: HashSet[FuncId]): bool =
  for owner in valueOwners(v, cells):
    if owner.kind == okFrame and owner.frame notin live:
      return true

proc containsUnknown*(v: Value): bool =
  v.unknown

# Environments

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

proc flattenEnv*(env: Env): Env =
  ## Collapse a scope chain into one environment so analyses never mutate an
  ## enclosing frame by accident.
  result = newEnv()
  var chain: seq[Env]
  var current = env
  while current != nil:
    chain.add current
    current = current.parent
  for i in countdown(chain.high, 0):
    for name, info in chain[i].vars:
      result.vars[name] = info
    for name, id in chain[i].funcs:
      result.funcs[name] = id
    for cell, value in chain[i].cells:
      result.cells[cell] = value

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
  ## Merge two branch states.  Variables are taken from `a`; cells are joined.
  dst.vars = copyTable(a.vars)
  for name, info in b.vars:
    dst.vars[name] = info
  dst.funcs = copyTable(a.funcs)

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

proc newSummary(paramCount: int): FuncSummary =
  result = FuncSummary(result: emptyValue(),
                       paramWrites: newSeq[Value](paramCount),
                       cellWrites: initTable[CellId, Value]())
  for i in 0 ..< result.paramWrites.len:
    result.paramWrites[i] = emptyValue()

func `==`*(a, b: FuncSummary): bool =
  a.result == b.result and
    a.paramWrites == b.paramWrites and
    cellTableEqual(a.cellWrites, b.cellWrites) and
    a.invalidResult == b.invalidResult and
    a.invalidWrites == b.invalidWrites

# Analyzer: cells and preparation

proc newErrorAt(self: LifetimeAnalyzer, node: Node, kind: ErrorKind,
                placeholders: varargs[string, `$`]) =
  if not self.checking:
    return
  let t = node.token
  self.errors.add errors.newError(kind, t.file, t.line, t.col, t.lexeme.len,
                                  @placeholders)

proc newCell(self: LifetimeAnalyzer, owner: Owner, aggregate: bool): CellId =
  result = self.nextCell
  inc self.nextCell
  self.cellInfos[result] = CellInfo(owner: owner, aggregate: aggregate)

proc ownerFor(self: LifetimeAnalyzer, funcId: FuncId): Owner =
  if funcId == 0:
    Owner(kind: okGlobal)
  else:
    Owner(kind: okFrame, frame: funcId)

proc getOrCreateVarCell(self: LifetimeAnalyzer, decl: Decl, name: string,
                        funcId: FuncId): CellId =
  let key = cast[pointer](decl)
  if key notin self.varCells:
    self.varCells[key] = initTable[string, CellId]()
  if name in self.varCells[key]:
    return self.varCells[key][name]
  result = self.newCell(self.ownerFor(funcId), aggregate = false)
  self.varCells[key][name] = result

proc getVarCell(self: LifetimeAnalyzer, decl: Decl, name: string): CellId =
  let key = cast[pointer](decl)
  if key in self.varCells and name in self.varCells[key]:
    return self.varCells[key][name]
  # A missing pre-assigned cell is a bug, but treating it as global keeps the
  # analysis running instead of crashing on malformed input.
  result = self.newCell(Owner(kind: okGlobal), aggregate = false)
  if key notin self.varCells:
    self.varCells[key] = initTable[string, CellId]()
  self.varCells[key][name] = result

proc getNodeCell(self: LifetimeAnalyzer, node: Expr): CellId =
  let key = cast[pointer](node)
  if key in self.nodeCells:
    return self.nodeCells[key]
  result = self.newCell(self.ownerFor(self.currentFunc), aggregate = true)
  self.nodeCells[key] = result

proc seedTarget(self: LifetimeAnalyzer, loc: CellId): CellId =
  if loc in self.seedTargets:
    return self.seedTargets[loc]
  result = self.newCell(Owner(kind: okGlobal), aggregate = true)
  self.seedTargets[loc] = result

proc collectFunctions(self: LifetimeAnalyzer, stmt: Stmt, parent: FuncId,
                      globalScope: bool) =
  if stmt == nil:
    return
  case stmt.kind
  of nkBlock:
    for child in Block(stmt).stmts:
      self.collectFunctions(child, parent, globalScope)
  of nkFuncDecl:
    let decl = FuncDecl(stmt)
    if decl.body == nil:
      return
    let id = self.nextFunc
    inc self.nextFunc
    self.functions[id] = FunctionInfo(id: id, decl: decl, parent: parent,
                                      isGlobal: globalScope,
                                      captures: initHashSet[CellId]())
    self.byNode[cast[pointer](decl)] = id
    if decl.overloadId != 0:
      self.byOverload[decl.overloadId] = id
    self.collectFunctions(decl.body, id, false)
  of nkBranch:
    let branch = Branch(stmt)
    self.collectFunctions(branch.ifThen, parent, false)
    for item in branch.elifs:
      self.collectFunctions(item.elifThen, parent, false)
    if branch.elseThen != nil:
      self.collectFunctions(branch.elseThen, parent, false)
  of nkWhile:
    self.collectFunctions(While(stmt).body, parent, false)
  else:
    discard

proc assignExprCells(self: LifetimeAnalyzer, expr: Expr, funcId: FuncId) =
  if expr == nil:
    return
  case expr.kind
  of nkAlloc:
    let alloc = Alloc(expr)
    if cast[pointer](alloc) notin self.nodeCells:
      self.nodeCells[cast[pointer](alloc)] =
        self.newCell(self.ownerFor(funcId), aggregate = true)
    self.assignExprCells(alloc.count, funcId)
  of nkArrayLit:
    let lit = ArrayLit(expr)
    if cast[pointer](lit) notin self.nodeCells:
      self.nodeCells[cast[pointer](lit)] =
        self.newCell(self.ownerFor(funcId), aggregate = true)
    for element in lit.elements:
      self.assignExprCells(element, funcId)
  of nkBinary:
    self.assignExprCells(Binary(expr).lvalue, funcId)
    self.assignExprCells(Binary(expr).rvalue, funcId)
  of nkUnary:
    self.assignExprCells(Unary(expr).value, funcId)
  of nkCall:
    let call = Call(expr)
    self.assignExprCells(call.value, funcId)
    for arg in call.arguments:
      self.assignExprCells(arg, funcId)
  of nkIndex:
    let index = Index(expr)
    self.assignExprCells(index.target, funcId)
    self.assignExprCells(index.index, funcId)
  of nkSlice:
    let slice = SliceExpr(expr)
    self.assignExprCells(slice.target, funcId)
    self.assignExprCells(slice.start, funcId)
    self.assignExprCells(slice.finish, funcId)
  of nkField:
    self.assignExprCells(Field(expr).target, funcId)
  of nkCast:
    self.assignExprCells(Cast(expr).value, funcId)
  else:
    discard

proc assignCells(self: LifetimeAnalyzer, stmt: Stmt, funcId: FuncId) =
  if stmt == nil:
    return
  case stmt.kind
  of nkBlock:
    for child in Block(stmt).stmts:
      self.assignCells(child, funcId)
  of nkDecl:
    let decl = Decl(stmt)
    for entry in decl.declEntries:
      discard self.getOrCreateVarCell(decl, entry.name, funcId)
      self.assignExprCells(entry.value, funcId)
  of nkFuncDecl:
    let decl = FuncDecl(stmt)
    let key = cast[pointer](decl)
    if decl.body == nil or key notin self.byNode:
      return
    let id = self.byNode[key]
    for arg in decl.arguments:
      for entry in arg.declEntries:
        discard self.getOrCreateVarCell(arg, entry.name, id)
        self.assignExprCells(entry.value, id)
    self.assignCells(decl.body, id)
  of nkBranch:
    let branch = Branch(stmt)
    self.assignExprCells(branch.cond, funcId)
    self.assignCells(branch.ifThen, funcId)
    for item in branch.elifs:
      self.assignExprCells(item.cond, funcId)
      self.assignCells(item.elifThen, funcId)
    if branch.elseThen != nil:
      self.assignCells(branch.elseThen, funcId)
  of nkWhile:
    self.assignExprCells(While(stmt).cond, funcId)
    self.assignCells(While(stmt).body, funcId)
  of nkReturn:
    self.assignExprCells(Return(stmt).value, funcId)
  of nkExprStmt:
    self.assignExprCells(ExprStmt(stmt).expr, funcId)
  else:
    discard

proc seedBuiltins(self: LifetimeAnalyzer) =
  # Built-ins live outside the AST.  Seed them with their fixed, empty summary
  # so first-class references and calls through function values participate in
  # the may-call sets without being summarized or checked.
  for builtinId in 1 .. builtinCount():
    let spec = builtinAt(builtinId)
    let id = self.nextFunc
    inc self.nextFunc
    let decl = builtinDecl(spec)
    self.functions[id] = FunctionInfo(id: id, decl: decl, parent: 0,
      isGlobal: true, builtinId: builtinId,
      captures: initHashSet[CellId](),
      summary: newSummary(decl.arguments.len))
    self.builtinFuncs[builtinId] = id
    self.globalFuncs.mgetOrPut(spec.name, @[]).add id

proc prepare(self: LifetimeAnalyzer, tree: Stmt) =
  self.collectFunctions(tree, 0, true)
  self.assignCells(tree, 0)

  if tree.kind == nkBlock:
    for stmt in Block(tree).stmts:
      case stmt.kind
      of nkDecl:
        let decl = Decl(stmt)
        for entry in decl.declEntries:
          let typ = if decl.mut: newMutableType(decl.typ) else: decl.typ
          let loc = self.getVarCell(decl, entry.name)
          self.globalVarInfos[entry.name] = VarInfo(typ: typ, loc: loc)
          self.globalVarOrder.add entry.name
      of nkFuncDecl:
        let key = cast[pointer](stmt)
        if key in self.byNode:
          let id = self.byNode[key]
          if self.functions[id].isGlobal:
            self.globalFuncs.mgetOrPut(stmt.token.lexeme, @[]).add id
      else:
        discard

  # Built-ins are seeded after the source globals so an unresolved fallback
  # through `globalFuncs` prefers a user function when a name has both.
  self.seedBuiltins()

proc globalIds(self: LifetimeAnalyzer): seq[FuncId] =
  for id, info in self.functions:
    if info.isGlobal and info.builtinId == 0:
      result.add id
  result.sort()

proc matchingFunctions(self: LifetimeAnalyzer, typ: Type): HashSet[FuncId] =
  result = initHashSet[FuncId]()
  let want = unwrapMutable(typ)
  if want.kind != typeFunc:
    return
  for id, info in self.functions:
    let have = unwrapMutable(functionType(info.decl))
    if sameType(have, want):
      result.incl id

proc functionValue(self: LifetimeAnalyzer, id: FuncId): Value =
  result = emptyValue()
  if id in self.functions:
    result.funcs.incl id
    for cell in self.functions[id].captures:
      result.captures.incl CellRef(kind: crCell, cell: cell)

proc buildGlobalEnv(self: LifetimeAnalyzer): Env =
  result = newEnv()
  for name, ids in self.globalFuncs:
    if ids.len > 0:
      result.funcs[name] = ids[0]
  for name in self.globalVarOrder:
    if name notin self.globalVarInfos:
      continue
    let info = self.globalVarInfos[name]
    result.vars[name] = info
    if isPointerType(info.typ) or isSliceType(info.typ):
      let target = self.seedTarget(info.loc)
      result.cells[info.loc] = cellValue(target)
      let inner = elementType(info.typ)
      if isFuncType(inner):
        result.cells[target] = funcsUnknownValue()
      elif isReferenceType(inner):
        result.cells[target] = unknownValue()
      else:
        result.cells[target] = emptyValue()
    elif isFuncType(info.typ):
      result.cells[info.loc] = funcsUnknownValue()
    elif isReferenceType(info.typ):
      result.cells[info.loc] = unknownValue()
    else:
      result.cells[info.loc] = emptyValue()

proc setupParams(self: LifetimeAnalyzer, env: Env, decl: FuncDecl,
                 id: FuncId) =
  for index, arg in decl.arguments:
    for entry in arg.declEntries:
      let loc = self.getVarCell(arg, entry.name)
      let typ = if arg.mut: newMutableType(arg.typ) else: arg.typ
      env.vars[entry.name] = VarInfo(typ: typ, loc: loc)
      if isFuncType(typ):
        env.cells[loc] = funcParamValue(id, index)
      elif isPointerType(typ) or isSliceType(typ):
        env.cells[loc] = callerValue(id, index)
      elif isReferenceType(typ):
        # A by-value struct that contains a reference points at caller-owned
        # memory too.
        env.cells[loc] = callerValue(id, index)
      else:
        env.cells[loc] = emptyValue()

proc buildFunctionEnv(self: LifetimeAnalyzer, id: FuncId,
                      lexicalEnv: Env): Env =
  let info = self.functions[id]
  if info.isGlobal or lexicalEnv == nil:
    result = self.buildGlobalEnv()
  else:
    result = flattenEnv(lexicalEnv)
  self.setupParams(result, info.decl, id)

# Stores

proc invalidStore(self: LifetimeAnalyzer, node: Node, value: Value,
                  viaCall: bool) =
  if not self.checking:
    self.currentSummary.invalidWrites = true
    return
  if value.unknown:
    self.newErrorAt(node, errUnknownLifetime)
  elif viaCall:
    self.newErrorAt(node, errArgLifetimeEscape)
  else:
    self.newErrorAt(node, errStoreLocalPointer)

proc storeIntoSymbolicCaller(self: LifetimeAnalyzer, env: Env, fn: FuncId,
                             index: int, value: Value, node: Node,
                             viaCall: bool) =
  if value.unknown or value.containsFrame(self.cellInfos):
    self.invalidStore(node, value, viaCall)
    return
  if fn == self.currentFunc and index >= 0 and
      index < self.currentSummary.paramWrites.len:
    self.currentSummary.paramWrites[index].add value

proc storeIntoCell(self: LifetimeAnalyzer, env: Env, cell: CellId,
                   value: Value, node: Node, viaCall = false) =
  if cell notin self.cellInfos:
    self.invalidStore(node, value, viaCall)
    return
  let info = self.cellInfos[cell]
  case info.owner.kind
  of okGlobal:
    if value.unknown or value.containsFrame(self.cellInfos):
      self.invalidStore(node, value, viaCall)
      return
    let old = env.getCell(cell)
    env.cells[cell] = if info.aggregate: union(old, value) else: value
    self.currentSummary.cellWrites.mgetOrPut(cell, emptyValue()).add value
  of okFrame:
    if info.owner.frame == self.currentFunc:
      let old = env.getCell(cell)
      env.cells[cell] = if info.aggregate: union(old, value) else: value
    else:
      # A captured cell of an enclosing frame.  The current frame dies before
      # that cell, so a reference back into it cannot be stored there.
      if value.unknown or value.containsFrame(self.cellInfos) or
          value.containsCaller(self.cellInfos):
        self.invalidStore(node, value, viaCall)
        return
      let old = env.getCell(cell)
      env.cells[cell] = if info.aggregate: union(old, value) else: value
      self.currentSummary.cellWrites.mgetOrPut(cell, emptyValue()).add value
  of okCaller:
    if value.unknown or value.containsFrame(self.cellInfos):
      self.invalidStore(node, value, viaCall)
      return
    if info.owner.fn == self.currentFunc and info.owner.index >= 0 and
        info.owner.index < self.currentSummary.paramWrites.len:
      self.currentSummary.paramWrites[info.owner.index].add value

proc storeValue(self: LifetimeAnalyzer, env: Env, target: Value, value: Value,
                node: Node, viaCall = false) =
  if target.unknown:
    if value.unknown or value.containsFrame(self.cellInfos) or
        value.containsCaller(self.cellInfos):
      self.invalidStore(node, value, viaCall)
    return
  for r in target.cells:
    case r.kind
    of crCell:
      self.storeIntoCell(env, r.cell, value, node, viaCall)
    of crCaller:
      self.storeIntoSymbolicCaller(env, r.fn, r.index, value, node, viaCall)

# Dereference and lvalues

proc taint(self: LifetimeAnalyzer, env: Env, expr: Expr): Value

proc deref(self: LifetimeAnalyzer, env: Env, value: Value): Value =
  result = emptyValue()
  result.unknown = value.unknown
  result.funcsUnknown = value.funcsUnknown
  if value.callerContents.len > 0 or value.funcParams.len > 0:
    # The analysis does not model memory beyond one level of caller contents.
    result.unknown = true
  for r in value.cells:
    case r.kind
    of crCell:
      result.add env.getCell(r.cell)
    of crCaller:
      result.add callerContentsValue(r.fn, r.index)

proc lvalueCells(self: LifetimeAnalyzer, env: Env, expr: Expr): Value =
  if expr == nil:
    return unknownValue()
  case expr.kind
  of nkSymbol:
    var found = false
    let info = lookupVar(env, expr.token.lexeme, found)
    if found:
      return cellValue(info.loc)
    emptyValue()
  of nkUnary:
    let unary = Unary(expr)
    if unary.token.kind == tkHash:
      return self.taint(env, unary.value)
    unknownValue()
  of nkBinary:
    let binary = Binary(expr)
    if binary.token.kind in {tkPlus, tkMinus} and
        expr.resolvedTypeSet and isPointerType(expr.resolvedType):
      return self.taint(env, expr)
    unknownValue()
  of nkIndex:
    # Writing through an index writes into the target's storage.
    return self.taint(env, Index(expr).target)
  of nkField:
    # Assigning a struct field changes the storage of the struct value.
    # Slice fields are not assignable through a read-only target, and sema
    # rejects writes through `data`/`len`.
    self.lvalueCells(env, Field(expr).target)
  else:
    unknownValue()

# Expressions

proc taintSymbol(self: LifetimeAnalyzer, env: Env, sym: Symbol): Value =
  if sym.resolvedBuiltin != 0 and sym.resolvedBuiltin in self.builtinFuncs:
    return self.functionValue(self.builtinFuncs[sym.resolvedBuiltin])
  if sym.resolvedOverloadId != 0 and sym.resolvedOverloadId in self.byOverload:
    return self.functionValue(self.byOverload[sym.resolvedOverloadId])

  var found = false
  let info = lookupVar(env, sym.token.lexeme, found)
  if found:
    if self.currentFunc != 0:
      let owner = ownerOf(CellRef(kind: crCell, cell: info.loc), self.cellInfos)
      if owner.kind == okFrame and owner.frame != self.currentFunc:
        self.functions[self.currentFunc].captures.incl info.loc
    return env.getCell(info.loc)

  let name = sym.token.lexeme
  if name in env.funcs:
    return self.functionValue(env.funcs[name])
  if name in self.globalFuncs and self.globalFuncs[name].len > 0:
    var ids = initHashSet[FuncId]()
    for id in self.globalFuncs[name]:
      ids.incl id
    return funcValue(ids)
  emptyValue()

proc callEffects(self: LifetimeAnalyzer, env: Env, expr: Call): Value

proc taint(self: LifetimeAnalyzer, env: Env, expr: Expr): Value =
  if expr == nil:
    return emptyValue()
  case expr.kind
  of nkNumber, nkBool, nkInvalid:
    emptyValue()
  of nkSymbol:
    self.taintSymbol(env, Symbol(expr))
  of nkAlloc:
    let alloc = Alloc(expr)
    discard self.taint(env, alloc.count)
    let cell = self.getNodeCell(alloc)
    let elem = unwrapMutable(alloc.elemType)
    if isFuncType(elem):
      env.cells[cell] = funcsUnknownValue()
    elif isPointerType(elem):
      env.cells[cell] = unknownValue()
    else:
      env.cells[cell] = emptyValue()
    cellValue(cell)
  of nkArrayLit:
    let lit = ArrayLit(expr)
    var content = emptyValue()
    for element in lit.elements:
      content.add self.taint(env, element)
    let cell = self.getNodeCell(lit)
    env.cells[cell] = content
    cellValue(cell)
  of nkUnary:
    let unary = Unary(expr)
    case unary.token.kind
    of tkAddr:
      self.lvalueCells(env, unary.value)
    of tkHash:
      self.deref(env, self.taint(env, unary.value))
    else:
      discard self.taint(env, unary.value)
      emptyValue()
  of nkBinary:
    let binary = Binary(expr)
    if binary.token.kind == tkEquals:
      let target = self.lvalueCells(env, binary.lvalue)
      let value = self.taint(env, binary.rvalue)
      self.storeValue(env, target, value, binary)
      return value
    let left = self.taint(env, binary.lvalue)
    let right = self.taint(env, binary.rvalue)
    case binary.token.kind
    of tkPlus, tkMinus, tkStar, tkSlash, tkPercent:
      # Arithmetic can move a pointer or rescale a pointer difference.  Keep
      # the provenance of both operands even when the result is an int, so a
      # frame-derived offset cannot be laundered back into a pointer later.
      let leftPointer = binary.lvalue.resolvedTypeSet and
        isPointerType(binary.lvalue.resolvedType)
      let rightPointer = binary.rvalue.resolvedTypeSet and
        isPointerType(binary.rvalue.resolvedType)
      if leftPointer and not rightPointer:
        union(left, asPointerOffset(right))
      elif rightPointer and not leftPointer:
        union(asPointerOffset(left), right)
      else:
        union(left, right)
    else:
      emptyValue()
  of nkIndex:
    # Reading an element reads from the storage the slice views.
    let index = Index(expr)
    discard self.taint(env, index.index)
    self.deref(env, self.taint(env, index.target))
  of nkSlice:
    # A sub-slice is a view over the same storage.
    let slice = SliceExpr(expr)
    discard self.taint(env, slice.start)
    discard self.taint(env, slice.finish)
    self.taint(env, slice.target)
  of nkField:
    let field = Field(expr)
    if expr.resolvedTypeSet and isReferenceType(expr.resolvedType):
      # A reference field (including a struct field and slice `.data`) carries
      # the provenance stored in the struct/slice itself.
      self.taint(env, field.target)
    else:
      emptyValue()
  of nkCast:
    # An explicit cast changes the type, not the provenance of the value.
    self.taint(env, Cast(expr).value)
  of nkCall:
    self.callEffects(env, Call(expr))
  else:
    emptyValue()

proc callEffects(self: LifetimeAnalyzer, env: Env, expr: Call): Value =
  let callee = self.taint(env, expr.value)
  var args: seq[Value]
  for arg in expr.arguments:
    args.add self.taint(env, arg)
  var argContents: seq[Value]
  for value in args:
    argContents.add self.deref(env, value)

  var candidates = initHashSet[FuncId]()
  if expr.resolvedBuiltin != 0 and expr.resolvedBuiltin in self.builtinFuncs:
    candidates.incl self.builtinFuncs[expr.resolvedBuiltin]
  elif expr.resolvedOverloadId != 0 and expr.resolvedOverloadId in self.byOverload:
    candidates.incl self.byOverload[expr.resolvedOverloadId]
  else:
    for id in callee.funcs:
      candidates.incl id
    if callee.funcsUnknown or callee.funcParams.len > 0:
      let typ =
        if expr.value.resolvedTypeSet: expr.value.resolvedType
        else: Type()
      for id in self.matchingFunctions(typ):
        candidates.incl id

  var combined = emptyValue()
  for id in candidates:
    if id notin self.functions:
      continue
    let summary = self.functions[id].summary
    if summary.invalidWrites:
      continue
    if not summary.invalidResult:
      combined.add substitute(summary.result, id, args, argContents)
    for i in 0 ..< min(summary.paramWrites.len, args.len):
      let written = substitute(summary.paramWrites[i], id, args, argContents)
      if not written.isEmpty:
        self.storeValue(env, args[i], written, expr, viaCall = true)
    for cell, value in summary.cellWrites:
      let written = substitute(value, id, args, argContents)
      if not written.isEmpty:
        self.storeIntoCell(env, cell, written, expr, viaCall = true)

  if callee.unknown:
    for i, argExpr in expr.arguments:
      if argExpr.resolvedTypeSet and
          not isReferenceType(argExpr.resolvedType):
        continue
      let value = args[i]
      if value.unknown or value.containsFrame(self.cellInfos) or
          value.containsCaller(self.cellInfos):
        self.invalidStore(expr, value, viaCall = true)
    combined.add unknownValue()

  combined

# Statements

proc analyzeBlock(self: LifetimeAnalyzer, bodyBlock: Block, env: Env)
proc computeFunctionSummary(self: LifetimeAnalyzer, id: FuncId,
                            lexicalEnv: Env)
proc computeNestedFixpoint(self: LifetimeAnalyzer, id: FuncId,
                           lexicalEnv: Env)
proc checkFunction(self: LifetimeAnalyzer, id: FuncId, lexicalEnv: Env)

proc analyzeDecl(self: LifetimeAnalyzer, decl: Decl, env: Env) =
  for entry in decl.declEntries:
    let loc = self.getVarCell(decl, entry.name)
    let typ = if decl.mut: newMutableType(decl.typ) else: decl.typ
    env.vars[entry.name] = VarInfo(typ: typ, loc: loc)
    if entry.value != nil:
      let value = self.taint(env, entry.value)
      self.storeIntoCell(env, loc, value, entry.value)
    else:
      # An uninitialized reference (including a struct that contains one) has
      # unknown provenance.  Treating it as empty would let it escape.
      env.cells[loc] =
        if isReferenceType(typ): unknownValue() else: emptyValue()

proc analyzeReturn(self: LifetimeAnalyzer, node: Return, env: Env) =
  if node.value == nil:
    return
  let value = self.taint(env, node.value)
  let isReference =
    not node.value.resolvedTypeSet or
    isReferenceType(node.value.resolvedType)
  if self.checking:
    if not isReference:
      return
    if value.unknown:
      self.newErrorAt(node.value, errUnknownLifetime)
    elif value.containsFrame(self.cellInfos):
      self.newErrorAt(node.value, errReturnLocalPointer)
  else:
    # Scalar results keep their hidden provenance so a caller cannot launder a
    # frame-derived offset through a helper that returns an int.
    self.currentSummary.result.add value

proc analyzeBranch(self: LifetimeAnalyzer, node: Branch, env: Env) =
  discard self.taint(env, node.cond)
  let pre = cloneEnv(env)
  var states: seq[Env]

  let thenEnv = cloneEnv(pre)
  self.analyzeBlock(node.ifThen, thenEnv)
  states.add thenEnv

  for item in node.elifs:
    let elifEnv = cloneEnv(pre)
    discard self.taint(elifEnv, item.cond)
    self.analyzeBlock(item.elifThen, elifEnv)
    states.add elifEnv

  if node.elseThen != nil:
    let elseEnv = cloneEnv(pre)
    self.analyzeBlock(node.elseThen, elseEnv)
    states.add elseEnv
  else:
    states.add cloneEnv(pre)

  var merged = cloneEnv(pre)
  for state in states:
    mergeInto(merged, merged, state)
  env.cells = merged.cells
  # Branch-local declarations do not leak out of the branch.
  env.vars = pre.vars
  env.funcs = pre.funcs

proc analyzeWhile(self: LifetimeAnalyzer, node: While, env: Env) =
  discard self.taint(env, node.cond)
  let pre = cloneEnv(env)
  var state = cloneEnv(pre)

  let savedChecking = self.checking
  self.checking = false
  for _ in 0 ..< MaxSummaryIterations:
    let next = cloneEnv(state)
    discard self.taint(next, node.cond)
    self.analyzeBlock(node.body, next)
    if sameState(state, next):
      state = next
      break
    state = mergeEnv(state, state, next)
  self.checking = savedChecking

  env.cells = state.cells
  env.vars = pre.vars
  env.funcs = pre.funcs

  if savedChecking:
    # Re-run once with diagnostics enabled, starting from the converged state.
    let final = cloneEnv(state)
    discard self.taint(final, node.cond)
    self.analyzeBlock(node.body, final)
    let merged = mergeEnv(env, env, final)
    env.cells = merged.cells
    env.vars = pre.vars
    env.funcs = pre.funcs

proc analyzeStmt(self: LifetimeAnalyzer, stmt: Stmt, env: Env) =
  if stmt == nil:
    return
  case stmt.kind
  of nkBlock:
    self.analyzeBlock(Block(stmt), env)
  of nkDecl:
    self.analyzeDecl(Decl(stmt), env)
  of nkExprStmt:
    discard self.taint(env, ExprStmt(stmt).expr)
  of nkReturn:
    self.analyzeReturn(Return(stmt), env)
  of nkBranch:
    self.analyzeBranch(Branch(stmt), env)
  of nkWhile:
    self.analyzeWhile(While(stmt), env)
  of nkFuncDecl:
    let decl = FuncDecl(stmt)
    let key = cast[pointer](decl)
    if key notin self.byNode:
      return
    let id = self.byNode[key]
    if self.functions[id].isGlobal and self.currentFunc == 0:
      return
    env.funcs[decl.token.lexeme] = id
    self.computeNestedFixpoint(id, env)
    if self.checking:
      self.checkFunction(id, env)
  of nkBreak, nkContinue, nkInvalid:
    discard
  else:
    discard

proc analyzeBlock(self: LifetimeAnalyzer, bodyBlock: Block, env: Env) =
  if bodyBlock == nil:
    return
  for stmt in bodyBlock.stmts:
    self.analyzeStmt(stmt, env)

# Summaries and checking

proc computeFunctionSummary(self: LifetimeAnalyzer, id: FuncId,
                            lexicalEnv: Env) =
  if id notin self.functions:
    return
  let info = self.functions[id]
  let savedFunc = self.currentFunc
  let savedSummary = self.currentSummary
  let savedChecking = self.checking

  self.currentFunc = id
  self.currentSummary = newSummary(info.decl.arguments.len)
  self.checking = false

  let env = self.buildFunctionEnv(id, lexicalEnv)
  self.analyzeBlock(info.decl.body, env)

  var summary = self.currentSummary
  let retType =
    if info.decl.mut: newMutableType(info.decl.returnType)
    else: info.decl.returnType
  # Scalar results can carry a hidden frame-derived offset.  They are not an
  # escape by themselves, so keep them available for call-site substitution.
  # Only reference results make the summary invalid.
  summary.invalidResult = isReferenceType(retType) and
    (summary.result.unknown or summary.result.containsFrame(self.cellInfos))
  self.functions[id].summary = summary

  self.currentFunc = savedFunc
  self.currentSummary = savedSummary
  self.checking = savedChecking

proc computeNestedFixpoint(self: LifetimeAnalyzer, id: FuncId,
                           lexicalEnv: Env) =
  for _ in 0 ..< MaxSummaryIterations:
    let before = self.functions[id].summary
    self.computeFunctionSummary(id, lexicalEnv)
    if self.functions[id].summary == before:
      break

proc checkFunction(self: LifetimeAnalyzer, id: FuncId, lexicalEnv: Env) =
  if id notin self.functions:
    return
  let info = self.functions[id]
  let savedFunc = self.currentFunc
  let savedSummary = self.currentSummary
  let savedChecking = self.checking

  self.currentFunc = id
  self.currentSummary = newSummary(info.decl.arguments.len)
  self.checking = true

  let env = self.buildFunctionEnv(id, lexicalEnv)
  self.analyzeBlock(info.decl.body, env)

  self.currentFunc = savedFunc
  self.currentSummary = savedSummary
  self.checking = savedChecking

proc computeAllSummaries(self: LifetimeAnalyzer) =
  let ids = self.globalIds()
  for _ in 0 ..< MaxSummaryIterations:
    var changed = false
    for id in ids:
      let before = self.functions[id].summary
      self.computeFunctionSummary(id, nil)
      if self.functions[id].summary != before:
        changed = true
    if not changed:
      break

proc checkProgram(self: LifetimeAnalyzer, tree: Stmt) =
  let savedFunc = self.currentFunc
  let savedSummary = self.currentSummary
  let savedChecking = self.checking

  self.currentFunc = 0
  self.currentSummary = newSummary(0)
  self.checking = true
  let env = self.buildGlobalEnv()
  if tree.kind == nkBlock:
    self.analyzeBlock(Block(tree), env)

  self.currentFunc = savedFunc
  self.currentSummary = savedSummary
  self.checking = savedChecking

  for id in self.globalIds():
    self.checkFunction(id, nil)

# Entry point

proc analyzeLifetimes*(tree: Stmt, errors: ErrorContext) =
  var analyzer = LifetimeAnalyzer(
    errors: errors,
    cellInfos: initTable[CellId, CellInfo](),
    nextCell: 0,
    functions: initTable[FuncId, FunctionInfo](),
    byOverload: initTable[int, FuncId](),
    byNode: initTable[pointer, FuncId](),
    builtinFuncs: initTable[int, FuncId](),
    globalVarInfos: initTable[string, VarInfo](),
    globalVarOrder: @[],
    globalFuncs: initTable[string, seq[FuncId]](),
    varCells: initTable[pointer, Table[string, CellId]](),
    nodeCells: initTable[pointer, CellId](),
    seedTargets: initTable[CellId, CellId](),
    currentFunc: 0,
    currentSummary: newSummary(0),
    checking: false,
    nextFunc: 1)
  analyzer.prepare(tree)
  analyzer.computeAllSummaries()
  analyzer.checkProgram(tree)

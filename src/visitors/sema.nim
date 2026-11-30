import ../[ast, types, errors, builtins]
import ../parser/tokens
import std/[editdistance, tables, strutils]

type
  Sym = object
    token: Token
    symbolType: Type
    scopeDepth: Natural
    builtinId: int  # 0 = user symbol

  Overload = ref object
    signature: Type
    decl: FuncDecl
    defined: bool
    overloadId: int
    builtinId: int  # 0 = user overload

  Scope = ref object
    depth: Natural
    symbolTable: Table[string, Sym]
    typeTable: Table[string, Token]
    case isGlobal: bool
    of false: parent: Scope
    of true: discard

  ContextScopeKind = enum
    cskBranch = "branch"
    cskLoop = "loop"
    cskFunc = "func"
    cskFuncArguments = "func-arguments"

  ContextScope = object
    case kind*: ContextScopeKind
    of cskFunc:
      funcReturnType*: Type
      funcArgsDepth*: Natural
    else: discard

  Sema* = ref object
    errors*: ErrorContext
    files: FileTracker

    currentScope: Scope
    symbolScopeStack: Table[string, seq[Scope]]
    contextScopeStack: seq[ContextScope]
    overloadTable: Table[string, seq[Overload]]
    forwardOrder: seq[Overload]
    nextOverloadId: int

    # Full declarations of nominal types by name.  Struct fields may contain
    # name-only placeholders for self-references; this table resolves them.
    nominalTypes: Table[string, Type]

proc registerBuiltins(self: Sema)

proc newSema*(errors: ErrorContext, files: FileTracker = nil): Sema =
  result = Sema(errors: errors,
       files: files,
       currentScope: Scope(isGlobal: true, symbolTable: initTable[string, Sym](),
         typeTable: initTable[string, Token](), depth: 0),
       overloadTable: initTable[string, seq[Overload]](),
       nextOverloadId: 1,
       nominalTypes: initTable[string, Type]())
  result.registerBuiltins()

proc visit*(self: Sema, node: Expr): Type
proc visit*(self: Sema, node: Stmt): bool
proc controlAllReturnPaths(self: Sema, node: Stmt): bool

proc newSymbol(self: Sema, token: Token, typ: Type) =
  self.currentScope.symbolTable[token.lexeme] = Sym(token: token, symbolType: typ, 
    scopeDepth: self.currentScope.depth)
  self.symbolScopeStack.mgetOrPut(token.lexeme, @[]).add(self.currentScope)

proc registerBuiltins(self: Sema) =
  validateBuiltins()
  for id in 1 .. builtinCount():
    let spec = builtinAt(id)
    let funcType = builtinFuncType(spec)
    let overload = Overload(signature: funcType, decl: builtinDecl(spec),
      defined: true, overloadId: 0, builtinId: id)
    let hadSymbol = self.currentScope.symbolTable.hasKey(spec.name)
    self.overloadTable.mgetOrPut(spec.name, @[]).add overload
    if not hadSymbol:
      self.newSymbol(overload.decl.token, funcType)
    let name = spec.name
    var sym = self.currentScope.symbolTable[name]
    sym.builtinId = id
    self.currentScope.symbolTable[name] = sym

proc pushScope(self: Sema, scope: ContextScope) =
  let depth = self.currentScope.depth
  self.currentScope = Scope(isGlobal: false, symbolTable: initTable[string, Sym](),
    typeTable: initTable[string, Token](), parent: self.currentScope,
    depth: depth + 1)
  self.contextScopeStack.add(scope)

proc popScope(self: Sema) =
  let scope = self.currentScope
  for name in scope.symbolTable.keys:
    discard self.symbolScopeStack[name].pop()
  self.currentScope = scope.parent
  discard self.contextScopeStack.pop()

proc isLoopContext(self: Sema): bool =
  # A function body is a separate execution context: `break`, `continue`, and
  # `alloc` inside a nested function do not belong to the enclosing loop, even
  # if the function itself is declared in that loop.
  for i in countdown(self.contextScopeStack.high, 0):
    case self.contextScopeStack[i].kind
    of cskLoop: return true
    of cskFunc: return false
    else: discard
  return false

proc isFuncContext(self: Sema): bool =
  for scope in self.contextScopeStack:
    if scope.kind == cskFunc:
      return true
  return false

proc getFuncContext(self: Sema): ContextScope =
  for i in countdown(self.contextScopeStack.high, 0):
    if self.contextScopeStack[i].kind == cskFunc:
      return self.contextScopeStack[i]
  return ContextScope()

proc symbolExists(self: Sema, name: string): bool =
  name in self.symbolScopeStack and self.symbolScopeStack[name].len > 0

proc getSymbol(self: Sema, name: string): Sym =
  let scope = self.symbolScopeStack[name][^1]
  result = scope.symbolTable[name]

proc getGlobalOverloads(self: Sema, name: string): seq[Overload] =
  # Only globally declared functions participate in overloading. A local
  # variable or nested function with the same name must keep the old Sym path.
  if name in self.overloadTable and self.symbolExists(name):
    let innermost = self.symbolScopeStack[name][^1]
    if innermost.isGlobal and self.getSymbol(name).symbolType.kind == typeFunc:
      return self.overloadTable[name]
  return @[]

const maxSuggestionDistance = 2

proc suggestName(self: Sema, name: string): string =
  var bestDistance = high(int)
  for candidate, scopes in self.symbolScopeStack:
    if scopes.len == 0 or candidate == name:
      continue
    let distance = editDistance(name, candidate)
    if distance < bestDistance or
        (distance == bestDistance and candidate < result):
      bestDistance = distance
      result = candidate
  if bestDistance > maxSuggestionDistance:
    result = ""

proc symbolExistsInScope(self: Sema, name: string): bool =
  let exists = name in self.currentScope.symbolTable
  return exists

const fitSets: Table[TypeKind, set[TypeKind]] = {
  typeNumberLit: {typeNumberLit, typeInt},
  typeInt: {typeInt},
  typeBoolLit: {typeBoolLit, typeBool},
  typeBool: {typeBool},
}.toTable

proc fits(self: Sema, typ: Type, expectedType: Type): bool =
  if typ.kind == typeError or expectedType.kind == typeError:
    return true
  if typ.kind == typeMutable:
    return self.fits(typ.args[0], expectedType)
  if expectedType.kind == typeMutable:
    return self.fits(typ, expectedType.args[0])
  # Nominal types are distinct: they are compatible only with themselves.
  # Neither the underlying type nor another nominal type is accepted
  # implicitly; an explicit `as` cast is required.
  if typ.kind == typeUser or expectedType.kind == typeUser:
    return sameType(typ, expectedType)
  if typ.kind == typeFunc or expectedType.kind == typeFunc:
    return sameType(typ, expectedType)
  if typ.kind in {typePtr, typeSlice} or expectedType.kind in {typePtr, typeSlice}:
    return sameType(typ, expectedType)
  expectedType.kind in fitSets.getOrDefault(typ.kind, {})

proc conversionCost(self: Sema, typ: Type, expectedType: Type): int =
  # -1 means "does not fit", 0 is an exact match, positive values are
  # conversions. This is call-site specific: unlike `fits`, it distinguishes a
  # mutable argument passed to a mut parameter from one passed by value.
  if typ.kind == typeError or expectedType.kind == typeError:
    return 0

  if expectedType.kind == typeMutable:
    if typ.kind != typeMutable:
      return -1
    return self.conversionCost(typ.args[0], expectedType.args[0])

  if typ.kind == typeMutable:
    let innerCost = self.conversionCost(typ.args[0], expectedType)
    if innerCost < 0:
      return -1
    return 1 + innerCost

  if sameType(typ, expectedType):
    return 0
  if self.fits(typ, expectedType):
    return 1
  return -1

const unOpResult: Table[TokenKind, Table[TypeKind, TypeKind]] = {
  tkPlus:  {typeNumberLit: typeInt, typeInt: typeInt}.toTable,
  tkMinus: {typeNumberLit: typeInt, typeInt: typeInt}.toTable,
  tkNot:   {typeBoolLit: typeBool, typeBool: typeBool}.toTable,
}.toTable

const binOpResult: Table[TokenKind, Table[(TypeKind, TypeKind), TypeKind]] = {
  tkPlus:  {(typeNumberLit, typeNumberLit): typeInt,
            (typeInt, typeNumberLit): typeInt,
            (typeNumberLit, typeInt): typeInt,
            (typeInt, typeInt): typeInt}.toTable,
  tkMinus: {(typeNumberLit, typeNumberLit): typeInt,
            (typeInt, typeNumberLit): typeInt,
            (typeNumberLit, typeInt): typeInt,
            (typeInt, typeInt): typeInt}.toTable,
  tkStar:  {(typeNumberLit, typeNumberLit): typeInt,
            (typeInt, typeNumberLit): typeInt,
            (typeNumberLit, typeInt): typeInt,
            (typeInt, typeInt): typeInt}.toTable,
  tkSlash: {(typeNumberLit, typeNumberLit): typeInt,
            (typeInt, typeNumberLit): typeInt,
            (typeNumberLit, typeInt): typeInt,
            (typeInt, typeInt): typeInt}.toTable,
  tkPercent: {(typeNumberLit, typeNumberLit): typeInt,
              (typeInt, typeNumberLit): typeInt,
              (typeNumberLit, typeInt): typeInt,
              (typeInt, typeInt): typeInt}.toTable,
  tkGt:  {(typeNumberLit, typeNumberLit): typeBool,
           (typeInt, typeNumberLit): typeBool,
           (typeNumberLit, typeInt): typeBool,
           (typeInt, typeInt): typeBool}.toTable,
  tkLt:  {(typeNumberLit, typeNumberLit): typeBool,
           (typeInt, typeNumberLit): typeBool,
           (typeNumberLit, typeInt): typeBool,
           (typeInt, typeInt): typeBool}.toTable,
  tkGe:  {(typeNumberLit, typeNumberLit): typeBool,
           (typeInt, typeNumberLit): typeBool,
           (typeNumberLit, typeInt): typeBool,
           (typeInt, typeInt): typeBool}.toTable,
  tkLe:  {(typeNumberLit, typeNumberLit): typeBool,
           (typeInt, typeNumberLit): typeBool,
           (typeNumberLit, typeInt): typeBool,
           (typeInt, typeInt): typeBool}.toTable,
  tkEq:  {(typeNumberLit, typeNumberLit): typeBool,
           (typeInt, typeNumberLit): typeBool,
           (typeNumberLit, typeInt): typeBool,
           (typeInt, typeInt): typeBool,
           (typeBoolLit, typeBoolLit): typeBool,
           (typeBool, typeBool): typeBool,
           (typeBoolLit, typeBool): typeBool,
           (typeBool, typeBoolLit): typeBool}.toTable,
  tkNe:  {(typeNumberLit, typeNumberLit): typeBool,
           (typeInt, typeNumberLit): typeBool,
           (typeNumberLit, typeInt): typeBool,
           (typeInt, typeInt): typeBool,
           (typeBoolLit, typeBoolLit): typeBool,
           (typeBool, typeBool): typeBool,
           (typeBoolLit, typeBool): typeBool,
           (typeBool, typeBoolLit): typeBool}.toTable,
  tkAnd: {(typeBoolLit, typeBoolLit): typeBool,
          (typeBool, typeBool): typeBool,
          (typeBoolLit, typeBool): typeBool,
          (typeBool, typeBoolLit): typeBool}.toTable,
  tkOr:  {(typeBoolLit, typeBoolLit): typeBool,
          (typeBool, typeBool): typeBool,
          (typeBoolLit, typeBool): typeBool,
          (typeBool, typeBoolLit): typeBool}.toTable,
}.toTable

proc binResult(token: TokenKind, ltype, rtype: Type): TypeKind =
  var ltyp: Type = ltype
  var rtyp: Type = rtype
  if ltype.kind == typeMutable:
    ltyp = ltype.args[0]
  if rtype.kind == typeMutable:
    rtyp = rtype.args[0]
  binOpResult.getOrDefault(token, initTable[(TypeKind, TypeKind), TypeKind]()).getOrDefault(
    (ltyp.kind, rtyp.kind), typeError)

proc unResult(token: TokenKind, typ: Type): TypeKind =
  var ltyp: Type = typ
  if typ.kind == typeMutable:
    ltyp = typ.args[0]
  unOpResult.getOrDefault(token, initTable[TypeKind, TypeKind]()).getOrDefault(
    ltyp.kind, typeError)

proc typeOfKind(kind: TypeKind): Type =
  case kind
  of typeInt: newIntType()
  of typeBool: newBoolType()
  else: newErrorType()

template handleErrorType(self: Sema, types: varargs[Type]): untyped =
  for typ in types:
    if typ.kind == typeError:
      return typ

template manageErrorType(self: Sema, types: varargs[Type]): untyped =
  for typ in types:
    if typ.kind == typeError:
      return false

proc newError(self: Sema, node: Node, kind: ErrorKind, placeholders: varargs[string, `$`]) =
  let t = node.token
  self.errors.add errors.newError(kind, t.file, t.line, t.col, t.lexeme.len, @placeholders)

proc newError(self: Sema, token: Token, kind: ErrorKind, placeholders: varargs[string, `$`]) =
  self.errors.add errors.newError(kind, token.file, token.line, token.col,
    token.lexeme.len, @placeholders)

proc sameParams(a, b: Type): bool =
  if a.kind != typeFunc or b.kind != typeFunc:
    return false
  if a.funcArgTypes.len != b.funcArgTypes.len:
    return false
  for i in 0 ..< a.funcArgTypes.len:
    if not sameType(a.funcArgTypes[i], b.funcArgTypes[i]):
      return false
  return true

proc findOverload(overloads: seq[Overload], funcType: Type): int =
  for i, overload in overloads:
    if sameParams(overload.signature, funcType):
      return i
  return -1

proc overloadListLine(self: Sema, overload: Overload): string =
  let decl = overload.decl
  var args: seq[string]
  for arg in decl.arguments:
    args.add((if arg.mut: "mut " else: "") & arg.typ.toStr)
  let signature =
    (if decl.mut: "mut " else: "") & decl.returnType.toStr & " " &
    decl.token.lexeme & "(" & args.join(", ") & ")"
  if overload.builtinId != 0:
    # Built-in declarations have no real source location; do not print the
    # synthetic file id or line.
    return "built-in " & signature
  let file =
    if self.files != nil: self.files.uninternFile(decl.token.file)
    else: $decl.token.file
  file & " " & $decl.token.line & " - " & signature

proc overloadList(self: Sema, overloads: seq[Overload]): string =
  var lines: seq[string]
  for overload in overloads:
    lines.add self.overloadListLine(overload)
  lines.join("\n  ")

proc rejectNonFunctionName(self: Sema, node: Node, name: string): bool =
  if self.symbolExists(name):
    let sym = self.getSymbol(name)
    if sym.symbolType.kind != typeFunc:
      self.newError(node, errRedeclaration, name, sym.token.file, sym.token.line)
      return true
  return false

proc diagnosticTypeStr(typ: Type): string =
  if typ.kind == typeMutable:
    "mut " & diagnosticTypeStr(typ.args[0])
  else:
    typ.toStr

proc resolveNominal(self: Sema, typ: Type): Type =
  ## Struct bodies may contain name-only placeholders for self-references.
  ## Replace them with the full declaration when it is known.
  if typ.kind == typeUser and typ.args.len == 0 and
      self.nominalTypes.hasKey(typ.name):
    return self.nominalTypes[typ.name]
  typ

proc containsByValue(typ: Type, name: string): bool =
  ## True when a field of nominal type `name` would store the type in place,
  ## making it infinitely sized.  Pointers, slices, and functions break the
  ## cycle.
  let t = if typ.kind == typeMutable: typ.args[0] else: typ
  case t.kind
  of typeUser:
    if t.name == name:
      return true
    if t.args.len > 0:
      return containsByValue(t.args[0], name)
    return false
  of typePtr, typeSlice, typeFunc:
    return false
  of typeStruct:
    for field in t.fields:
      if containsByValue(field.typ, name):
        return true
    return false
  else:
    return false

proc canCast(self: Sema, sourceType, targetType: Type): bool =
  ## Explicit casts may cross one nominal boundary at a time.  They never
  ## insert an implicit conversion in either direction.
  var source = sourceType
  var target = targetType
  if source.kind == typeMutable:
    source = source.args[0]
  if target.kind == typeMutable:
    target = target.args[0]
  source = self.resolveNominal(source)
  target = self.resolveNominal(target)

  if source.kind == typeError or target.kind == typeError:
    return true
  if source.kind == typeVoid or target.kind == typeVoid:
    return false
  if sameType(source, target):
    return true

  if target.kind == typeUser:
    if target.args.len == 0:
      return false
    let underlying = target.args[0]
    if source.kind in {typeNumberLit, typeBoolLit}:
      return underlying.kind != typeUser and self.fits(source, underlying)
    return sameType(source, underlying)

  if source.kind == typeUser:
    if source.args.len == 0:
      return false
    return sameType(source.args[0], target)

  if source.kind in {typeNumberLit, typeBoolLit} or
      target.kind in {typeNumberLit, typeBoolLit}:
    return self.fits(source, target)

  if source.kind == typePtr and target.kind == typePtr:
    return true
  if source.kind == typeSlice and target.kind == typeSlice:
    return sameType(source.args[0], target.args[0])
  if source.kind == typeFunc and target.kind == typeFunc:
    return sameType(source, target)
  return false

proc isConstantExpr(node: Expr): bool =
  if node == nil:
    return false
  case node.kind
  of nkNumber, nkBool:
    return true
  of nkUnary:
    let unary = Unary(node)
    return unary.token.kind in {tkPlus, tkMinus, tkNot} and
      isConstantExpr(unary.value)
  of nkBinary:
    let binary = Binary(node)
    return binary.token.kind != tkEquals and
      isConstantExpr(binary.lvalue) and isConstantExpr(binary.rvalue)
  of nkCast:
    return isConstantExpr(Cast(node).value)
  else:
    return false

proc visit*(self: Sema, node: Number): Type =
  return newNumberLitType()

proc visit*(self: Sema, node: Bool): Type =
  return newBoolLitType()

proc visit*(self: Sema, node: Symbol): Type =
  let name = node.token.lexeme
  if not self.symbolExists(name):
    self.newError(node, errUnknownSymbol, name, self.suggestName(name))
    return newErrorType()

  let overloads = self.getGlobalOverloads(name)
  if overloads.len == 1:
    node.resolvedOverloadId = overloads[0].overloadId
    node.resolvedBuiltin = overloads[0].builtinId
    return overloads[0].signature
  elif overloads.len > 1:
    self.newError(node, errAmbiguousFunctionReference, name)
    return newErrorType()

  let symbolType = self.getSymbol(name).symbolType
  # Only a mutable symbol grants write access through a pointer value.
  node.grantsWrite = symbolType.kind == typeMutable
  return symbolType

proc visitExpected(self: Sema, node: Expr, expectedType: Type): Type =
  # A bare function name needs an expected type to pick one of its overloads.
  let expectedInner =
    if expectedType.kind == typeMutable: expectedType.args[0]
    else: expectedType

  if node.kind == nkSymbol and expectedInner.kind == typeFunc:
    let sym = Symbol(node)
    let overloads = self.getGlobalOverloads(sym.token.lexeme)
    if overloads.len > 1:
      for overload in overloads:
        if sameType(overload.signature, expectedInner):
          sym.resolvedOverloadId = overload.overloadId
          sym.resolvedBuiltin = overload.builtinId
          node.resolvedType = overload.signature
          node.resolvedTypeSet = true
          return overload.signature

  return self.visit(node)

proc visit*(self: Sema, node: Binary): Type =
  node.grantsWrite = false
  let ltype = self.visit(node.lvalue)
  if ltype.kind == typeError:
    discard self.visit(node.rvalue)
    return ltype

  if node.token.kind == tkEquals:
    if ltype.kind != typeMutable:
      discard self.visit(node.rvalue)
      # A range is a temporary view, not assignable storage. Distinguish it
      # from ordinary immutable lvalues so the diagnostic can suggest writing
      # through the view's elements instead.
      let kind = if node.lvalue.kind == nkSlice: errSliceAssignment
                 else: errImmutableAssignment
      self.newError(node, kind, node.lvalue.toStr(), ltype.toStr())
      return newErrorType()

    let inner = ltype.args[0]
    let rtype = self.visitExpected(node.rvalue, inner)
    if rtype.kind == typeError:
      return rtype

    if not self.fits(rtype, inner):
      self.newError(node, errBinaryMismatch, node.token.mean(), inner.toStr & " " & node.token.lexeme & " " & rtype.toStr)
      return newErrorType()
    node.grantsWrite = node.lvalue.grantsWrite
    return newMutableType(inner)

  let rtype = self.visit(node.rvalue)
  if rtype.kind == typeError:
    return rtype

  let lbase = if ltype.kind == typeMutable: ltype.args[0] else: ltype
  let rbase = if rtype.kind == typeMutable: rtype.args[0] else: rtype

  if lbase.kind == typePtr or rbase.kind == typePtr:
    case node.token.kind
    of tkPlus:
      if lbase.kind == typePtr and self.fits(rtype, newIntType()):
        node.grantsWrite = node.lvalue.grantsWrite
        return lbase
      if rbase.kind == typePtr and self.fits(ltype, newIntType()):
        node.grantsWrite = node.rvalue.grantsWrite
        return rbase
    of tkMinus:
      if lbase.kind == typePtr and self.fits(rtype, newIntType()):
        node.grantsWrite = node.lvalue.grantsWrite
        return lbase
      if lbase.kind == typePtr and rbase.kind == typePtr and sameType(lbase, rbase):
        return newIntType()
    else:
      discard

    self.newError(node, errBinaryMismatch, node.token.mean(),
      diagnosticTypeStr(ltype) & " " & node.token.lexeme & " " & diagnosticTypeStr(rtype))
    return newErrorType()

  let res = binResult(node.token.kind, ltype, rtype)
  if res == typeError:
    self.newError(node, errBinaryMismatch, node.token.mean(), ltype.toStr & " " & node.token.lexeme & " " & rtype.toStr)
    return newErrorType()
  return typeOfKind(res)

proc visit*(self: Sema, node: Unary): Type =
  node.grantsWrite = false
  var typ = self.visit(node.value)
  self.handleErrorType(typ)

  if node.token.kind == tkHash:
    let original = typ
    if typ.kind == typeMutable:
      typ = typ.args[0]

    if typ.kind != typePtr:
      self.newError(node.value, errDerefNonPointer, diagnosticTypeStr(original))
      return newErrorType()

    # Write access is an expression property: only a mutable pointer symbol,
    # a mutable return value, or an expression derived from them grants it.
    # `alloc` and `addr` deliberately do not.
    let writable = node.value.grantsWrite
    node.grantsWrite = writable
    if writable:
      return newMutableType(typ.args[0])
    return typ.args[0]

  elif node.token.kind == tkAddr:
    if typ.kind != typeMutable:
      self.newError(node.value, errAddrFromImmutable, node.value.toStr())
      return newErrorType()
    # Taking an address does not make the resulting pointer writable; bind it
    # to a mutable pointer symbol to obtain write access.
    return newPtrType(typ.args[0])

  else:
    let res = unResult(node.token.kind, typ)
    if res == typeError:
      self.newError(node, errUnaryMismatch, node.token.mean(), typ.toStr)
      return newErrorType()
    return typeOfKind(res)

proc resolveOverloadCall(self: Sema, node: Call,
    overloads: seq[Overload]): Type =
  var argTypes: seq[Type]
  for a in node.arguments:
    let t = self.visit(a)
    if t.kind == typeError:
      return newErrorType()
    argTypes.add t

  var candidates: seq[Overload]
  var bestCost = high(int)
  for overload in overloads:
    let signature = overload.signature
    if argTypes.len != signature.funcArgTypes.len:
      continue

    var totalCost = 0
    var matched = true
    for i in 0 ..< argTypes.len:
      let cost = self.conversionCost(argTypes[i], signature.funcArgTypes[i])
      if cost < 0:
        matched = false
        break
      totalCost += cost

    if not matched:
      continue

    if totalCost < bestCost:
      bestCost = totalCost
      candidates = @[overload]
    elif totalCost == bestCost:
      candidates.add overload

  var argsStr = ""
  for i, typ in argTypes:
    if i > 0:
      argsStr.add ", "
    argsStr.add diagnosticTypeStr(typ)

  let name = Symbol(node.value).token.lexeme

  if candidates.len == 1:
    node.resolvedOverloadId = candidates[0].overloadId
    node.resolvedBuiltin = candidates[0].builtinId
    let callee = Symbol(node.value)
    callee.resolvedOverloadId = candidates[0].overloadId
    callee.resolvedBuiltin = candidates[0].builtinId
    node.value.resolvedType = candidates[0].signature
    node.value.resolvedTypeSet = true
    let returnType = candidates[0].signature.funcReturnType[]
    node.isVoidCall = returnType.kind == typeVoid
    node.grantsWrite = returnType.kind == typeMutable
    return returnType
  elif candidates.len > 1:
    self.newError(node, errAmbiguousCall, name, argsStr,
      self.overloadList(candidates))
    return newErrorType()
  else:
    self.newError(node, errNoMatchingOverload, name, argsStr,
      self.overloadList(overloads))
    return newErrorType()

proc visit*(self: Sema, node: Call): Type =
  var overloads: seq[Overload]
  if node.value.kind == nkSymbol:
    overloads = self.getGlobalOverloads(Symbol(node.value).token.lexeme)
    if overloads.len > 1:
      return self.resolveOverloadCall(node, overloads)

  let callee = self.visit(node.value)
  if callee.kind == typeError:
    return callee

  let callable =
    if callee.kind == typeMutable: callee.args[0]
    else: callee

  if callable.kind != typeFunc:
    for a in node.arguments:
      discard self.visit(a)
    self.newError(node.value, errNotCallable, node.value.toStr)
    return newErrorType()

  if node.arguments.len != callable.funcArgTypes.len:
    for a in node.arguments:
      discard self.visit(a)
    self.newError(node, errWrongArity, $node.arguments.len,
      $callable.funcArgTypes.len)
    return newErrorType()

  for i, arg in node.arguments:
    let t = self.visitExpected(arg, callable.funcArgTypes[i])
    if t.kind == typeError:
      return t

    if self.conversionCost(t, callable.funcArgTypes[i]) < 0:
      self.newError(arg, errArgMismatch, arg.toStr,
                   diagnosticTypeStr(t),
                   diagnosticTypeStr(callable.funcArgTypes[i]))
      return newErrorType()

  if overloads.len == 1:
    node.resolvedOverloadId = overloads[0].overloadId
    node.resolvedBuiltin = overloads[0].builtinId

  node.isVoidCall = callable.funcReturnType[].kind == typeVoid
  # A mutable return value carries write access; an immutable one does not.
  node.grantsWrite = callable.funcReturnType[].kind == typeMutable
  return callable.funcReturnType[]

proc visit*(self: Sema, node: Alloc): Type =
  # Freshly allocated memory is not writable by itself: write access must come
  # from a mutable pointer symbol that stores the result.
  node.grantsWrite = false

  var inLoop = false
  if self.isLoopContext():
    self.newError(node, errAllocInLoop)
    inLoop = true

  let countT = self.visit(node.count)
  self.handleErrorType(countT)

  if node.elemType.kind == typeError:
    return newErrorType()

  if node.elemType.kind == typeVoid:
    self.newError(node, errAllocVoid)
    return newErrorType()

  if not self.fits(countT, newIntType()):
    self.newError(node.count, errAllocCount, diagnosticTypeStr(countT))
    return newErrorType()

  if inLoop:
    return newErrorType()

  return newPtrType(node.elemType)

proc visit*(self: Sema, node: ArrayLit): Type =
  # An array literal allocates storage, so it is not writable by itself.
  node.grantsWrite = false

  var failed = false
  if self.isLoopContext():
    self.newError(node, errAllocInLoop)
    failed = true

  var elemType: Type
  var firstUnchecked = 0

  if node.hasElemType:
    elemType = node.elemType
    if elemType.kind == typeError:
      return newErrorType()
    if elemType.kind == typeVoid:
      self.newError(node, errAllocVoid)
      return newErrorType()
  elif node.elements.len == 0:
    self.newError(node, errArrayTypeRequired)
    return newErrorType()
  else:
    elemType = self.visit(node.elements[0])
    if elemType.kind == typeError:
      return elemType

    while elemType.kind == typeMutable:
      elemType = elemType.args[0]

    if elemType.kind == typeNumberLit:
      elemType = newIntType()
    elif elemType.kind == typeBoolLit:
      elemType = newBoolType()
    elif elemType.kind == typeVoid:
      self.newError(node.elements[0], errAllocVoid)
      return newErrorType()

    firstUnchecked = 1

  # Store the inferred or explicit element type for code generation. The
  # `hasElemType` flag still records whether `of T` was written in the source.
  node.elemType = elemType

  for i in firstUnchecked ..< node.elements.len:
    let element = node.elements[i]
    let typ = self.visitExpected(element, elemType)

    if typ.kind == typeError:
      failed = true
      continue

    if not self.fits(typ, elemType):
      self.newError(element, errDoesNotFit, diagnosticTypeStr(typ),
                   diagnosticTypeStr(elemType))
      failed = true

  if failed:
    return newErrorType()

  return newSliceType(elemType)

proc visit*(self: Sema, node: Index): Type =
  node.grantsWrite = false
  let targetType = self.visit(node.target)
  self.handleErrorType(targetType)

  let indexType = self.visit(node.index)
  self.handleErrorType(indexType)

  var sliceType = targetType
  if sliceType.kind == typeMutable:
    sliceType = sliceType.args[0]

  if sliceType.kind != typeSlice:
    self.newError(node.target, errSubscriptTarget,
      diagnosticTypeStr(targetType))
    return newErrorType()

  if not self.fits(indexType, newIntType()):
    self.newError(node.index, errSubscriptType, diagnosticTypeStr(indexType))
    return newErrorType()

  # Indexing does not create new storage: write access is inherited from the
  # slice expression. The result is `mut T` only when a write is possible.
  node.grantsWrite = node.target.grantsWrite
  let elemType = sliceType.args[0]
  if node.grantsWrite:
    return newMutableType(elemType)
  return elemType

proc visit*(self: Sema, node: SliceExpr): Type =
  node.grantsWrite = false
  let targetType = self.visit(node.target)
  self.handleErrorType(targetType)

  let startType = self.visit(node.start)
  self.handleErrorType(startType)
  let finishType = self.visit(node.finish)
  self.handleErrorType(finishType)

  var baseType = targetType
  if baseType.kind == typeMutable:
    baseType = baseType.args[0]

  if baseType.kind notin {typeSlice, typePtr}:
    self.newError(node.target, errSubscriptTarget,
      diagnosticTypeStr(targetType))
    return newErrorType()

  if not self.fits(startType, newIntType()):
    self.newError(node.start, errSubscriptType, diagnosticTypeStr(startType))
    return newErrorType()

  if not self.fits(finishType, newIntType()):
    self.newError(node.finish, errSubscriptType, diagnosticTypeStr(finishType))
    return newErrorType()

  # A sub-slice is a view over the same storage. It grants write access only
  # when the target already does; assigning the view itself stays forbidden.
  node.grantsWrite = node.target.grantsWrite
  return newSliceType(baseType.args[0])

proc visit*(self: Sema, node: Cast): Type =
  node.grantsWrite = false
  let sourceType = self.visit(node.value)
  self.handleErrorType(sourceType)

  if not self.canCast(sourceType, node.typ):
    self.newError(node, errInvalidCast, diagnosticTypeStr(sourceType),
      diagnosticTypeStr(node.typ))
    return newErrorType()

  return node.typ

proc visit*(self: Sema, node: Field): Type =
  node.grantsWrite = false
  let targetType = self.visit(node.target)
  self.handleErrorType(targetType)

  var baseType = targetType
  var targetWritable = false
  if baseType.kind == typeMutable:
    targetWritable = true
    baseType = baseType.args[0]
  baseType = self.resolveNominal(baseType)

  if baseType.kind == typeSlice:
    case node.field.lexeme
    of "data":
      # The field itself is read-only, but it carries the target's write access
      # so that `#(x.data + i) = v` works for a writable slice.
      node.grantsWrite = node.target.grantsWrite
      return newPtrType(baseType.args[0])
    of "len":
      return newIntType()
    else:
      self.newError(node.field, errUnknownField,
        diagnosticTypeStr(targetType), node.field.lexeme)
      return newErrorType()

  # A nominal type is distinct: fields are available only on the struct that
  # the type was declared with (`type X:`), not on the type wrapped by `=` and
  # not on a slice wrapped by `=`.  An alias (`as`) is the target type itself,
  # so it reaches this code with the target's own kind.
  var structType = Type()
  if baseType.kind == typeStruct:
    structType = baseType
  elif baseType.kind == typeUser and baseType.args.len > 0 and
      baseType.args[0].kind == typeStruct:
    structType = baseType.args[0]

  if structType.kind == typeStruct:
    for field in structType.fields:
      if field.name == node.field.lexeme:
        let fieldType = self.resolveNominal(field.typ)
        if targetWritable:
          # A mutable struct variable may replace any field value.  Slice
          # fields keep their own write rule: replacing the slice handle is
          # possible, but writing through it is not implied by struct
          # mutability.
          node.grantsWrite = fieldType.kind != typeSlice
          return newMutableType(fieldType)
        return fieldType

  self.newError(node.field, errUnknownField,
    diagnosticTypeStr(targetType), node.field.lexeme)
  return newErrorType()

proc visit*(self: Sema, node: Block): bool =
  var unreachableFounder: Stmt
  var fromLine, toLine: Natural
  var hasUnreachableCode: bool

  for stmt in node.stmts:
    if unreachableFounder != nil:
      hasUnreachableCode = true
      toLine = stmt.token.line

    discard self.visit(stmt)

    if unreachableFounder == nil and self.controlAllReturnPaths(stmt):
      unreachableFounder = stmt
      fromLine = stmt.token.line + 1

  if hasUnreachableCode:
    self.newError(unreachableFounder, errUnreachableCode, fromLine, toLine)

  return true

proc visit*(self: Sema, node: ExprStmt): bool =
  self.manageErrorType(self.visit(node.expr))
  return true

proc visit*(self: Sema, node: Decl): bool =
  let expectedType = node.typ
  let symbolType = if node.mut: newMutableType(expectedType) else: expectedType
  var successfulness = true

  # Source order matters, because an initializer may reference a name declared
  # earlier on the same line.
  for entry in node.declEntries:
    if entry.value != nil:
      let typ = self.visitExpected(entry.value, expectedType)
      if typ.kind == typeError:
        successfulness = false

      if not self.fits(typ, expectedType):
        self.newError(entry.value, errDoesNotFit, typ.toStr, expectedType.toStr)
        successfulness = false

    if self.currentScope.typeTable.hasKey(entry.name):
      let previous = self.currentScope.typeTable[entry.name]
      self.newError(entry.token, errRedeclaration, entry.name,
        previous.file, previous.line)
      successfulness = false
    elif self.symbolExistsInScope(entry.name):
      let sym = self.getSymbol(entry.name)
      if sym.builtinId != 0:
        # Built-in symbols have no real source location, so the ordinary
        # redeclaration addinfo ("last declared in file 0") would be
        # misleading.  The name is already a function, which is exactly what
        # errFuncRedefinition reports.
        self.newError(entry.token, errFuncRedefinition, entry.name)
      else:
        let file = sym.token.file
        let line = sym.token.line
        self.newError(entry.token, errRedeclaration, entry.name, file, line)
      successfulness = false

    self.newSymbol(entry.token, symbolType)

  return successfulness

proc visit*(self: Sema, node: TypeDecl): bool =
  result = true
  if node.typ.kind == typeError:
    # The declaration did not parse; its diagnostics were already reported.
    # Do not register the name so a later declaration may use it.
    return true

  let name = node.token.lexeme

  if not self.currentScope.isGlobal:
    self.newError(node.token, errTypeOutsideGlobal, name)
    return false

  # Type names and value/function names share a namespace inside one scope.
  # Nested scopes may shadow an outer name.
  if self.currentScope.symbolTable.hasKey(name):
    let sym = self.currentScope.symbolTable[name]
    if sym.builtinId != 0:
      self.newError(node.token, errFuncRedefinition, name)
    else:
      self.newError(node.token, errRedeclaration, name,
        sym.token.file, sym.token.line)
    result = false

  if not self.currentScope.typeTable.hasKey(name):
    self.currentScope.typeTable[name] = node.token

  # Remember the full declaration so self-reference placeholders in fields can
  # be resolved later.  An alias (`as`) does not declare a new nominal type.
  if node.typ.kind == typeUser and node.operator.kind != tkAs:
    self.nominalTypes[name] = node.typ

  if node.body == nil:
    return result

  var seen = initTable[string, Token]()
  for stmt in node.body.stmts:
    if stmt.kind != nkDecl:
      # The parser rejects non-field statements in a struct body; do not add
      # a duplicate diagnostic if one ever reaches sema.
      continue

    let decl = Decl(stmt)
    if decl.mut:
      for entry in decl.declEntries:
        self.newError(entry.token, errIllformedField, entry.name)
      result = false

    for entry in decl.declEntries:
      if entry.name in seen:
        let previous = seen[entry.name]
        self.newError(entry.token, errRedeclaration, entry.name,
          previous.file, previous.line)
        result = false
      else:
        seen[entry.name] = entry.token

      if decl.typ.kind == typeVoid:
        self.newError(entry.token, errNonConcreteType, decl.typ.toStr)
        result = false
        continue

      if containsByValue(decl.typ, name):
        self.newError(entry.token, errRecursiveType, name)
        result = false
        continue

      if entry.value != nil:
        if not isConstantExpr(entry.value):
          self.newError(entry.token, errNotCompileTimeValue, entry.name)
          result = false
          continue

        let valueType = self.visitExpected(entry.value, decl.typ)
        if valueType.kind != typeError and not self.fits(valueType, decl.typ):
          self.newError(entry.value, errDoesNotFit, valueType.toStr,
            decl.typ.toStr)
          result = false

proc visit*(self: Sema, node: Branch): bool =
  let condType = self.visit(node.cond)
  let boolType = newBoolType()

  result = true

  if not self.fits(condType, boolType):
    self.newError(node, errDoesNotFit, condType.toStr, boolType.toStr)
    result = false

  self.pushScope(ContextScope(kind: cskBranch))
  if not self.visit(node.ifThen):
    result = false
  self.popScope()

  for (cond, elifThen) in node.elifs:
    let condType = self.visit(cond)

    if not self.fits(condType, boolType):
      self.newError(node, errDoesNotFit, condType.toStr, boolType.toStr)
      result = false

    self.pushScope(ContextScope(kind: cskBranch))
    if not self.visit(elifThen):
      result = false
    self.popScope()

  self.pushScope(ContextScope(kind: cskBranch))
  if node.elseThen != nil and not self.visit(node.elseThen):
    result = false
  self.popScope()

proc visit*(self: Sema, node: While): bool =
  let condType = self.visit(node.cond)
  let boolType = newBoolType()

  result = true

  if not self.fits(condType, boolType):
    self.newError(node, errDoesNotFit, condType.toStr, boolType.toStr)
    result = false

  self.pushScope(ContextScope(kind: cskLoop))
  if not self.visit(node.body):
    result = false
  self.popScope()

proc visit*(self: Sema, node: Break): bool =
  if not self.isLoopContext():
    self.newError(node, errContextScope, node.token.lexeme, cskLoop)
    return false
  return true

proc visit*(self: Sema, node: Continue): bool =
  if not self.isLoopContext():
    self.newError(node, errContextScope, node.token.lexeme, cskLoop)
    return false
  return true

proc exitsLoop(node: Stmt): bool =
  case node.kind
  of nkBreak:
    return true
  of nkBlock:
    for stmt in Block(node).stmts:
      if exitsLoop(stmt):
        return true
    return false
  of nkBranch:
    let branch = Branch(node)
    if exitsLoop(branch.ifThen):
      return true
    for (_, elifThen) in branch.elifs:
      if exitsLoop(elifThen):
        return true
    return branch.elseThen != nil and exitsLoop(branch.elseThen)
  # A break in a nested loop belongs to that loop, and a nested function has
  # its own loop context.
  of nkWhile, nkFuncDecl:
    return false
  else:
    return false

proc controlAllReturnPaths(self: Sema, node: Stmt): bool =
  case node.kind
  of nkBlock:
    for stmt in Block(node).stmts:
      if self.controlAllReturnPaths(stmt):
        return true
    return false
  of nkReturn:
    return true
  of nkBranch:
    let branch = Branch(node)
    if branch.elseThen == nil:
      return false
    if not self.controlAllReturnPaths(branch.ifThen):
      return false
    for (_, elifThen) in branch.elifs:
      if not self.controlAllReturnPaths(elifThen):
        return false
    return self.controlAllReturnPaths(branch.elseThen)
  of nkWhile:
    let loop = While(node)
    # `while true` never falls through unless a break can leave the loop.
    return loop.cond.kind == nkBool and Bool(loop.cond).value and
      not exitsLoop(loop.body)
  else:
    return false

proc sameParamNames(a, b: FuncDecl): bool =
  # Nim resolves a forward declaration and its definition as one proc only when
  # the parameter names match; otherwise they become two overloads.
  if a.arguments.len != b.arguments.len:
    return false
  for i in 0 ..< a.arguments.len:
    if a.arguments[i].token.lexeme != b.arguments[i].token.lexeme:
      return false
  return true

proc signatureStr(decl: FuncDecl): string =
  var args: seq[string]
  for arg in decl.arguments:
    args.add((if arg.mut: "mut " else: "") & arg.typ.toStr & " " &
      arg.token.lexeme)
  (if decl.mut: "mut " else: "") & decl.returnType.toStr & " " &
    decl.token.lexeme & "(" & args.join(", ") & ")"

proc visit*(self: Sema, node: FuncDecl): bool =
  var argTypes: seq[Type]

  for decl in node.arguments:
    for entry in decl.declEntries:
      if entry.value != nil:
        self.newError(entry.token, errDefaultForbidden, entry.name)
        # Defaults are forbidden, so treat the parameter as required from here on.
        # This also keeps the rest of the pipeline free of cascading errors and
        # prevents default values from leaking into codegen.
        decl.decls[entry.name].value = nil
    argTypes.add(if decl.mut: newMutableType(decl.typ) else: decl.typ)

  let returnType =
    if node.mut: newMutableType(node.returnType)
    else: node.returnType

  let funcType = newFuncType(returnType, argTypes)
  let name = node.token.lexeme

  result = true

  if self.currentScope.typeTable.hasKey(name):
    let previous = self.currentScope.typeTable[name]
    self.newError(node, errRedeclaration, name, previous.file, previous.line)
    return false

  if node.body == nil and not self.currentScope.isGlobal:
    self.newError(node, errForwardOutsideGlobal, name)
    return false

  if self.currentScope.isGlobal:
    if self.rejectNonFunctionName(node, name):
      return false

    let existing = self.overloadTable.getOrDefault(name, @[])
    let index = findOverload(existing, funcType)

    if node.body == nil:
      if index >= 0:
        let overload = existing[index]
        if sameType(overload.signature.funcReturnType[],
            funcType.funcReturnType[]):
          self.newError(node, errFuncRedefinition, name)
        else:
          self.newError(node, errOverloadByReturnType, name,
            signatureStr(overload.decl), signatureStr(node))
        return false

      if existing.len == 0 and self.symbolExists(name):
        self.newError(node, errFuncRedefinition, name)
        return false

      let overload = Overload(signature: funcType, decl: node, defined: false,
        overloadId: self.nextOverloadId)
      inc self.nextOverloadId

      node.overloadId = overload.overloadId
      if existing.len == 0:
        self.newSymbol(node.token, funcType)
      self.overloadTable.mgetOrPut(name, @[]).add overload
      self.forwardOrder.add overload

      # Parameters of a forward declaration still have to be validated (default
      # values in particular), even though their scope is discarded immediately.
      self.pushScope(ContextScope(kind: cskFuncArguments))
      for decl in node.arguments:
        if not self.visit(decl):
          result = false
      self.popScope()
      return result

    if index >= 0:
      let overload = existing[index]

      if overload.defined:
        if sameType(overload.signature.funcReturnType[],
            funcType.funcReturnType[]):
          self.newError(node, errFuncRedefinition, name)
        else:
          self.newError(node, errOverloadByReturnType, name,
            signatureStr(overload.decl), signatureStr(node))
        return false

      if not sameType(overload.signature, funcType) or
          not sameParamNames(overload.decl, node):
        self.newError(node, errFuncSignatureMismatch, name,
          signatureStr(overload.decl), signatureStr(node))
        # A definition was found, it just does not match; do not report the same
        # forward again as unresolved during finalize.
        overload.defined = true
        return false

      overload.defined = true
      overload.decl = node
      node.overloadId = overload.overloadId

      # The symbol was already registered by the forward declaration; re-adding
      # it would push the scope twice into symbolScopeStack.
      var sym = self.currentScope.symbolTable[name]
      sym.token = node.token
      self.currentScope.symbolTable[name] = sym
    else:
      if existing.len == 0 and self.symbolExists(name):
        self.newError(node, errFuncRedefinition, name)
        return false

      let overload = Overload(signature: funcType, decl: node, defined: true,
        overloadId: self.nextOverloadId)
      inc self.nextOverloadId

      node.overloadId = overload.overloadId
      if existing.len == 0:
        self.newSymbol(node.token, funcType)
      self.overloadTable.mgetOrPut(name, @[]).add overload
  else:
    # Nested functions are allowed but cannot be overloaded.
    if self.rejectNonFunctionName(node, name):
      return false
    if self.symbolExists(name):
      self.newError(node, errFuncRedefinition, name)
      return false

    self.newSymbol(node.token, funcType)

  self.pushScope(ContextScope(kind: cskFuncArguments))

  for decl in node.arguments:
    if not self.visit(decl):
      result = false

  if not result:
    return false

  let funcArgsDepth = self.currentScope.depth
  self.pushScope(ContextScope(kind: cskFunc, funcReturnType: returnType,
    funcArgsDepth: funcArgsDepth))

  if not self.visit(node.body):
    result = false

  self.popScope()
  self.popScope()

  if node.body != nil and node.returnType.kind != typeVoid and
      not self.controlAllReturnPaths(node.body):
    self.newError(node, errNotAllPathsReturn)
    result = false

proc finalize*(self: Sema) =
  for overload in self.forwardOrder:
    if not overload.defined:
      self.newError(overload.decl, errUnresolvedForward,
        overload.decl.token.lexeme)

proc getMutabilitySource(self: Sema, node: Expr): Sym =
  case node.kind
  of nkBinary: return self.getMutabilitySource(Binary(node).lvalue)
  of nkUnary:  return self.getMutabilitySource(Unary(node).value)
  of nkCall:   return self.getMutabilitySource(Call(node).value)
  of nkSymbol: return self.getSymbol(node.token.lexeme)
  else:        raise newException(Exception, "A mutable expression cannot be generated by a non-symbol")

proc visit*(self: Sema, node: Return): bool =
  result = true
  
  if not self.isFuncContext():
    self.newError(node, errContextScope, node.token.lexeme, cskFunc)
    return false

  let context = self.getFuncContext() 

  if node.value != nil:
    let t = self.visitExpected(node.value, context.funcReturnType)
    self.manageErrorType(t)

    if context.funcReturnType.kind == typeVoid:
      self.newError(node, errVoidReturnValue)
      return false

    elif context.funcReturnType.kind == typeMutable and t.kind != typeMutable:
      self.newError(node, errImmutableReturn)
      return false

    elif not self.fits(t, context.funcReturnType):
      self.newError(node, errDoesNotFit, t.toStr, context.funcReturnType.toStr)
      return false

    if t.kind == typeMutable and context.funcReturnType.kind == typeMutable:
      let s = self.getMutabilitySource(node.value)

      if s.scopeDepth > context.funcArgsDepth:
        self.newError(node, errReturnDanglingMutable, s.token.lexeme,
          s.token.file, s.token.line)
        return false

  elif context.funcReturnType.kind != typeVoid:
    self.newError(node, errReturnValueExpected, context.funcReturnType.toStr)
    return false

proc visit*(self: Sema, node: Expr): Type =
  case node.kind
  of nkNumber: result = self.visit(Number(node))
  of nkBool:   result = self.visit(Bool(node))
  of nkSymbol: result = self.visit(Symbol(node))
  of nkBinary: result = self.visit(Binary(node))
  of nkUnary:  result = self.visit(Unary(node))
  of nkCall:   result = self.visit(Call(node))
  of nkAlloc:  result = self.visit(Alloc(node))
  of nkArrayLit: result = self.visit(ArrayLit(node))
  of nkIndex:  result = self.visit(Index(node))
  of nkSlice:  result = self.visit(SliceExpr(node))
  of nkField:  result = self.visit(Field(node))
  of nkCast:   result = self.visit(Cast(node))
  else: result = newErrorType()

  node.resolvedType = result
  node.resolvedTypeSet = true

proc visit*(self: Sema, node: Stmt): bool =
  case node.kind
  of nkBlock:    result = self.visit(Block(node))
  of nkExprStmt: result = self.visit(ExprStmt(node))
  of nkDecl:     result = self.visit(Decl(node))
  of nkTypeDecl: result = self.visit(TypeDecl(node))
  of nkBranch:   result = self.visit(Branch(node))
  of nkWhile:    result = self.visit(While(node))
  of nkBreak:    result = self.visit(Break(node))
  of nkContinue: result = self.visit(Continue(node))
  of nkFuncDecl: result = self.visit(FuncDecl(node))
  of nkReturn:   result = self.visit(Return(node))
  else: result = true
  
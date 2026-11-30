import ../[ast, types, builtins]
import ../parser/tokens
import ../errors
import std/[os, strutils, tables]

type
  FieldDefault = object
    name: string
    value: Expr

  Nimgen* = ref object
    indentLevel*: Natural = 0
    blockMarker*: string = ":"
    tmpCounter: Natural = 0
    errors*: ErrorContext
    syskovyPath*: string
    # Constant field initializers by declared nominal type name.  They are
    # applied when a struct variable has no source initializer.
    typeDefaults: Table[string, seq[FieldDefault]]

proc newNimgen*(errors: ErrorContext, syskovyPath: string = ""): Nimgen =
  doAssert errors != nil, "Nimgen requires an ErrorContext"
  result = Nimgen(errors: errors)
  result.syskovyPath =
    if syskovyPath.len > 0: syskovyPath
    else: currentSourcePath().parentDir().parentDir() / "syskovy"

proc newError(self: Nimgen, token: Token, kind: ErrorKind,
              placeholders: varargs[string, `$`]) =
  self.errors.add errors.newError(kind, token.file, token.line, token.col,
    token.lexeme.len, @placeholders)

proc visit*(self: Nimgen, node: Expr): string
proc visit*(self: Nimgen, node: Stmt): string

template emit(args: varargs[string, `$`]): untyped =
  var parts: seq[string]
  for arg in args:
    parts.add $arg
  result.add parts.join("")

const nimKeywords = [
  "addr", "and", "as", "asm", "bind", "block", "break", "case", "cast",
  "concept", "const", "continue", "converter", "defer", "discard", "distinct",
  "div", "do", "elif", "else", "end", "enum", "except", "export", "finally",
  "for", "from", "func", "if", "import", "in", "include", "interface", "is",
  "isnot", "iterator", "let", "macro", "method", "mixin", "mod", "nil", "not",
  "notin", "object", "of", "or", "out", "proc", "ptr", "raise", "ref",
  "return", "shl", "shr", "static", "template", "try", "tuple", "type",
  "using", "var", "when", "while", "xor", "yield", "result"
]

const reservedNames = [
  "kovyRuntime", "kovyAlloca", "kovyAllocaZeroed", "kovyArrayLit",
  "kovySlice", "kovyIndex", "kovySliceRange", "KovySlice", "syskovy"
]

proc identKey(sym: string): string =
  # Nim identifiers ignore case (after the first character) and underscores.
  for i, c in sym:
    if c != '_':
      result.add(if i == 0: c else: toLowerAscii(c))

proc isReservedName(enc: string): bool =
  let key = identKey(enc)
  for name in reservedNames:
    if identKey(name) == key:
      return true
  # Built-in runtime procedures are referenced directly through kovyRuntime,
  # so a user identifier with the same Nim spelling must be escaped too.
  for id in 1 .. builtinCount():
    if identKey(builtinRuntime(id)) == key:
      return true

proc encChar(c: char): string =
  case c
  of '_': "zu"
  of 'z': "zz"
  else:
    if c.isDigit:        "z" & c
    elif c.isUpperAscii: "zc" & toLowerAscii(c)
    else:                $c

proc encodeIdent(sym: string): string =
  var enc = ""
  for c in sym:
    enc.add encChar(c)
  enc

proc normSym(sym: string): string =
  var enc = encodeIdent(sym)
  # Runtime names belong to the imported syskovy module. Prefixing with a
  # literal 'z' cannot collide with `encodeIdent` output: an input 'z' always
  # becomes "zz", so no regular identifier can start with "zk".
  if isReservedName(enc):
    enc = "z" & enc
  if enc in nimKeywords:
    result = "`" & enc & "`"
  else:
    result = enc

proc mangleFuncName(sym: string, overloadId: int): string =
  encodeIdent(sym) & "za" & $overloadId

proc pushScope(self: Nimgen) =
  self.indentLevel += 1

proc popScope(self: Nimgen) =
  self.indentLevel -= 1

proc visit*(self: Nimgen, node: Number): string =
  emit node.value

proc visit*(self: Nimgen, node: Bool): string =
  emit node.value

proc visit*(self: Nimgen, node: Symbol): string =
  if node.resolvedBuiltin != 0:
    emit "kovyRuntime.", builtinRuntime(node.resolvedBuiltin)
  elif node.resolvedOverloadId > 0:
    emit mangleFuncName(node.token.lexeme, node.resolvedOverloadId)
  else:
    emit normSym(node.token.lexeme)

proc visit*(self: Nimgen, node: Call): string =
  if node.resolvedBuiltin != 0:
    emit "kovyRuntime.", builtinRuntime(node.resolvedBuiltin)
  elif node.resolvedOverloadId > 0 and node.value.kind == nkSymbol:
    emit mangleFuncName(Symbol(node.value).token.lexeme,
      node.resolvedOverloadId)
  else:
    emit self.visit(node.value)
  emit "("
  var args: seq[string]
  for arg in node.arguments:
    args.add self.visit(arg)
  emit args.join(", "), ")"

template parenIfBin(it, n: untyped): string =
  var res: string
  let needsParens = n.kind == nkBinary or
    (n.kind == nkUnary and Unary(n).token.kind == tkAddr)
  if needsParens: res.add "("
  res.add it.visit(n)
  if needsParens: res.add ")"
  res

proc nimOp(k: Token): string =
  case k.kind:
  of tkSlash: "div"
  of tkPercent: "mod"
  of tkNot:   "not "
  else: k.lexeme

proc getReturnedLValue(self: Nimgen, expr: Expr): string =
  case expr.kind
  of nkBinary: return self.getReturnedLValue(Binary(expr).lvalue)
  of nkCall:   return self.visit(expr)
  else:        return self.visit(expr)

proc newTmp(self: Nimgen): string =
  result = "`kovy tmp " & $self.tmpCounter & "`"
  inc self.tmpCounter

proc visit*(self: Nimgen, node: Binary): string =
  let op = nimOp(node.token)
  if op == "=":
    if node.lvalue.kind == nkCall:
      let tmp = self.newTmp()
      emit "(block:\n"
      self.pushScope()
      let pad = "  ".repeat(self.indentLevel)
      emit pad, "let ", tmp, " = addr ", self.visit(node.lvalue), "\n"
      emit pad, tmp, "[] = ", self.visit(node.rvalue), "\n"
      emit pad, tmp, "[]"
      self.popScope()
      emit ")"
    else:
      emit "(", self.parenIfBin(node.lvalue), " ", op, " ",
           self.parenIfBin(node.rvalue), "; ",
           self.getReturnedLValue(node.lvalue), ")"
  else:
    emit self.parenIfBin(node.lvalue), " ", op, " ", self.parenIfBin(node.rvalue)

proc visit*(self: Nimgen, node: Unary): string =
  case node.token.kind
  of tkHash:
    emit "(", self.visit(node.value), ")[]"
  of tkAddr:
    emit "addr (", self.visit(node.value), ")"
  else:
    emit node.token.nimOp()
    if node.value.kind in {nkUnary, nkBinary}:
      emit "(", self.visit(node.value), ")"
    else:
      emit self.visit(node.value)

template indent(self: Nimgen): string =
  "  ".repeat(self.indentLevel)

proc visit*(self: Nimgen, node: Block): string =
  self.pushScope()
  emit self.blockMarker & "\n"
  self.blockMarker = ":"
  let len = node.stmts.len
  for n, stmt in node.stmts:
    emit self.indent(), self.visit(stmt)
    let newline = if len - n > 1: "\n" else: ""
    if stmt.kind in {nkBranch, nkWhile, nkFuncDecl, nkTypeDecl}:
      emit newline
    else:
      emit ";" & newline
  self.popScope()

proc visit*(self: Nimgen, node: ExprStmt): string =
  if node.expr.kind == nkBinary and (let expr = Binary(node.expr); expr).token.kind == tkEquals:
    emit self.visit(expr.lvalue) & " = " & self.visit(expr.rvalue)
  elif node.expr.kind == nkCall and Call(node.expr).isVoidCall:
    # Nim rejects `discard f()` when `f` returns void.
    emit self.visit(node.expr)
  else:
    emit "discard ", self.visit(node.expr)

proc nimType(self: Nimgen, typ: Type, token: Token): string =
  case typ.kind
  of typeFunc:
    var args: seq[string]
    for i, arg in typ.funcArgTypes:
      let argName = "a" & $i
      if arg.kind == typeMutable:
        args.add argName & ": var " & self.nimType(arg.args[0], token)
      else:
        args.add argName & ": " & self.nimType(arg, token)
    return "proc (" & args.join(", ") & "): " &
      self.nimType(typ.funcReturnType[], token)
  of typeMutable:
    return "var " & self.nimType(typ.args[0], token)
  of typePtr:
    if typ.args[0].kind == typeVoid:
      self.newError(token, errNonConcreteType, typ.toStr)
      return "pointer"
    let inner = self.nimType(typ.args[0], token)
    if typ.args[0].kind == typeFunc:
      return "ptr (" & inner & ")"
    return "ptr " & inner
  of typeSlice:
    if typ.args[0].kind == typeVoid:
      self.newError(token, errNonConcreteType, typ.toStr)
      return "kovyRuntime.KovySlice[int]"
    return "kovyRuntime.KovySlice[" &
      self.nimType(typ.args[0], token) & "]"
  of typeUser:
    return normSym(typ.name)
  else:
    return typ.toStr()

proc visit*(self: Nimgen, node: Alloc): string =
  let elem = self.nimType(node.elemType, node.token)
  let ptrType = self.nimType(newPtrType(node.elemType), node.token)
  # Function values are Nim closures, so their storage must be initialized
  # before assignment. Plain value types can stay uninitialized like C.
  let alloca =
    if node.elemType.kind == typeFunc: "kovyAllocaZeroed"
    else: "kovyAlloca"
  emit "cast[", ptrType, "](kovyRuntime.", alloca, "((",
       self.visit(node.count), ") * sizeof(", elem, ")))"

proc visit*(self: Nimgen, node: ArrayLit): string =
  let elem = self.nimType(node.elemType, node.token)
  var elements: seq[string]
  for element in node.elements:
    elements.add self.visit(element)
  emit "kovyRuntime.kovySlice(kovyRuntime.kovyArrayLit(",
       $node.elements.len, ", ", elem,
       (if elements.len > 0: ", " & elements.join(", ") else: ""), "), ",
       $node.elements.len, ")"

proc visit*(self: Nimgen, node: Index): string =
  emit "kovyRuntime.kovyIndex(", self.visit(node.target), ", ",
       self.visit(node.index), ")[]"

proc visit*(self: Nimgen, node: SliceExpr): string =
  emit "kovyRuntime.kovySliceRange(", self.visit(node.target), ", ",
       self.visit(node.start), ", ", self.visit(node.finish), ")"

proc visit*(self: Nimgen, node: Cast): string =
  if node.value.resolvedTypeSet and sameType(node.value.resolvedType, node.typ):
    # An alias is already the target type; an identity cast would add no
    # information and can be rejected for closure values.
    emit self.visit(node.value)
  else:
    emit "cast[", self.nimType(node.typ, node.token), "](",
         self.visit(node.value), ")"

proc visit*(self: Nimgen, node: Field): string =
  emit "(", self.visit(node.target), ").", normSym(node.field.lexeme)

proc fieldDefault(self: Nimgen, typeName, fieldName: string): Expr =
  if self.typeDefaults.hasKey(typeName):
    for item in self.typeDefaults[typeName]:
      if item.name == fieldName:
        return item.value

proc defaultCtor(self: Nimgen, typ: Type): string =
  ## Build a Nim object constructor for the constant field defaults of a
  ## nominal struct.  A field whose own struct type has defaults is initialized
  ## recursively, so defaults nested by value are preserved.
  let t = if typ.kind == typeMutable: typ.args[0] else: typ
  if t.kind != typeUser or t.args.len == 0 or t.args[0].kind != typeStruct:
    return ""

  var parts: seq[string]
  for field in t.args[0].fields:
    let explicit = self.fieldDefault(t.name, field.name)
    if explicit != nil:
      parts.add normSym(field.name) & ": " & self.visit(explicit)
    else:
      let nested = self.defaultCtor(field.typ)
      if nested.len > 0:
        parts.add normSym(field.name) & ": " & nested

  if parts.len > 0:
    return normSym(t.name) & "(" & parts.join(", ") & ")"

proc visit*(self: Nimgen, node: TypeDecl): string =
  if node.typ.kind == typeError:
    return ""

  let name = normSym(node.token.lexeme)

  if node.operator.kind == tkColon:
    if node.typ.kind != typeUser or node.typ.args.len == 0 or
        node.typ.args[0].kind != typeStruct:
      return ""
    let structType = node.typ.args[0]

    # Field initializers are constant defaults.  Nim objects cannot carry
    # per-field defaults, so record them and apply a constructor wherever a
    # variable of this type is declared without an initializer.
    if node.body != nil:
      var defaults: seq[FieldDefault]
      for stmt in node.body.stmts:
        if stmt.kind == nkDecl:
          for entry in Decl(stmt).declEntries:
            if entry.value != nil:
              defaults.add FieldDefault(name: entry.name, value: entry.value)
      self.typeDefaults[node.token.lexeme] = defaults

    emit "type ", name, " = object"
    for field in structType.fields:
      emit "\n", self.indent(), "  ", normSym(field.name), ": ",
           self.nimType(field.typ, node.token)
  else:
    # `type X = T` and `type X as T` both use an alias in generated Nim: the
    # nominal distinction is already enforced by sema, and the alias keeps
    # assignment and field access free of runtime conversion.
    let underlying =
      if node.operator.kind == tkAs: node.typ
      elif node.typ.kind == typeUser and node.typ.args.len > 0: node.typ.args[0]
      else: node.typ
    emit "type ", name, " = ", self.nimType(underlying, node.token)

proc visit*(self: Nimgen, node: Decl): string =
  let typ = self.nimType(node.typ, node.token)
  let ctor = self.defaultCtor(node.typ)
  for i, entry in node.declEntries:
    if i > 0:
      emit "; "
    # `let` requires an initializer in Nim, so uninitialized declarations use
    # `var`; Kovy's own sema still enforces immutability for non-mut symbols.
    emit (if node.mut or (entry.value == nil and ctor.len == 0): "var " else: "let "),
         normSym(entry.name), ": ", typ
    if entry.value != nil:
      emit " = ", self.visit(entry.value)
    elif ctor.len > 0:
      emit " = ", ctor

proc visit*(self: Nimgen, node: Branch): string =
  emit "if ", self.visit(node.cond), self.visit(node.ifThen)

  for (cond, elifThen) in node.elifs:
    emit "\n", self.indent(), "elif ", self.visit(cond), self.visit(elifThen)

  if node.elseThen != nil:
    emit "\n", self.indent(), "else", self.visit(node.elseThen)

proc visit*(self: Nimgen, node: While): string =
  emit "while ", self.visit(node.cond), self.visit(node.body)

proc visit*(self: Nimgen, node: Break): string =
  emit "break"

proc visit*(self: Nimgen, node: Continue): string =
  emit "continue"

proc visit*(self: Nimgen, node: FuncDecl): string =
  let name =
    if node.overloadId > 0: mangleFuncName(node.token.lexeme, node.overloadId)
    else: normSym(node.token.lexeme)
  emit "proc ", name, "("

  var args: seq[string]
  for decl in node.arguments:
    for entry in decl.declEntries:
      args.add normSym(entry.name) & (if decl.mut: ": var " else: ": ") & self.nimType(decl.typ, decl.token)

  emit args.join(", "), ")" & (if node.mut: ": var " else: ": ") & self.nimType(node.returnType, node.token)

  if node.body != nil:
    self.blockMarker = " = "
    emit self.visit(node.body)

proc visit*(self: Nimgen, node: Return): string =
  emit "return"
  if node.value != nil:
    emit " ", self.visit(node.value)

proc visit*(self: Nimgen, node: Expr): string =
  case node.kind
  of nkNumber: self.visit(Number(node))
  of nkBool:   self.visit(Bool(node))
  of nkSymbol: self.visit(Symbol(node))
  of nkBinary: self.visit(Binary(node))
  of nkUnary:  self.visit(Unary(node))
  of nkCall:   self.visit(Call(node))
  of nkAlloc:  self.visit(Alloc(node))
  of nkArrayLit: self.visit(ArrayLit(node))
  of nkIndex:  self.visit(Index(node))
  of nkSlice:  self.visit(SliceExpr(node))
  of nkField:  self.visit(Field(node))
  of nkCast:   self.visit(Cast(node))
  else: ""

proc visit*(self: Nimgen, node: Stmt): string =
  case node.kind
  of nkBlock:    self.visit(Block(node))
  of nkExprStmt: self.visit(ExprStmt(node))
  of nkDecl:     self.visit(Decl(node))
  of nkBranch:   self.visit(Branch(node))
  of nkWhile:    self.visit(While(node))
  of nkBreak:    self.visit(Break(node))
  of nkContinue: self.visit(Continue(node))
  of nkFuncDecl: self.visit(FuncDecl(node))
  of nkTypeDecl: self.visit(TypeDecl(node))
  of nkReturn:   self.visit(Return(node))
  else: ""

proc emit*(ng: Nimgen, node: Node): string =
  emit "import \"", ng.syskovyPath.replace('\\', '/'),
       "\" as kovyRuntime except kovyAlloca, kovyAllocaZeroed, kovyArrayLit\n\n"
  emit "block", ng.visit(Block(node))
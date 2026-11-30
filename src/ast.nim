import parser/tokens
import std/[strutils]
import std/[sequtils]
import std/[tables]
import std/[algorithm]
import types

type
  NodeKind* = enum
    nkInvalid
    nkNumber
    nkBool
    nkBinary
    nkUnary
    nkBlock
    nkSymbol
    nkExprStmt
    nkDecl
    nkBranch
    nkWhile
    nkBreak
    nkContinue
    nkFuncDecl
    nkReturn
    nkCall
    nkAlloc
    nkArrayLit
    nkIndex
    nkSlice
    nkField
    nkCast
    nkTypeDecl

  Node* = ref object of RootObj
    kind*: NodeKind
    token*: Token
    
  Expr* = ref object of Node
    grantsWrite*: bool  # sema result: pointer expression grants write access
    resolvedType*: Type  # sema result: the expression's type
    resolvedTypeSet*: bool  # distinguishes a real type from default Type()
  Stmt* = ref object of Node

  InvalidExpr* = ref object of Expr
  InvalidStmt* = ref object of Stmt

  Number* = ref object of Expr
    value*: int
  Bool* = ref object of Expr
    value*: bool
  Binary* = ref object of Expr
    lvalue*: Expr
    rvalue*: Expr
  Unary* = ref object of Expr
    value*: Expr
  Block* = ref object of Stmt
    stmts*: seq[Stmt]
  Symbol* = ref object of Expr
    resolvedOverloadId*: int  # 0 = not a reference to a global function
    resolvedBuiltin*: int     # 0 = not a built-in, otherwise a 1-based id
  ExprStmt* = ref object of Stmt
    expr*: Expr
  Decl* = ref object of Stmt
    typ*: Type
    mut*: bool
    decls*: Table[string, tuple[token: Token, value: Expr]]
  Branch* = ref object of Stmt
    cond*: Expr
    ifThen*: Block
    elifs*: seq[tuple[cond: Expr, elifThen: Block]]
    elseThen*: Block
  While* = ref object of Stmt
    cond*: Expr
    body*: Block
  Break* = ref object of Stmt
  Continue* = ref object of Stmt
  FuncDecl* = ref object of Stmt
    returnType*: Type
    mut*: bool
    arguments*: seq[Decl]
    body*: Block
    overloadId*: int  # 0 = not assigned yet
  Return* = ref object of Stmt
    value*: Expr
  TypeDecl* = ref object of Stmt
    operator*: Token
    typ*: Type
    body*: Block
  Call* = ref object of Expr
    value*: Expr
    arguments*: seq[Expr]
    resolvedOverloadId*: int  # 0 = resolved without an overload set
    resolvedBuiltin*: int     # 0 = not a built-in, otherwise a 1-based id
    isVoidCall*: bool         # sema result: the callee returns void
  Alloc* = ref object of Expr
    count*: Expr
    elemType*: Type
  ArrayLit* = ref object of Expr
    elements*: seq[Expr]
    hasElemType*: bool         # an explicit `of T` was written
    elemType*: Type            # element type from `of T`
  Index* = ref object of Expr
    target*: Expr
    index*: Expr
  SliceExpr* = ref object of Expr
    target*: Expr
    start*: Expr
    finish*: Expr
  Field* = ref object of Expr
    target*: Expr
    field*: Token
  Cast* = ref object of Expr
    value*: Expr
    typ*: Type

proc newInvalidStmt*(token: Token): Stmt =
  InvalidStmt(kind: nkInvalid, token: token)

proc newInvalidExpr*(token: Token): Expr =
  InvalidExpr(kind: nkInvalid, token: token)

proc newNumber*(token: Token): Number =
  Number(kind: nkNumber, token: token, value: parseInt(token.lexeme))

proc newBool*(token: Token, value: bool): Bool =
  Bool(kind: nkBool, token: token, value: value)

proc newBinary*(token: Token, lvalue, rvalue: Expr): Binary =
  Binary(kind: nkBinary, token: token, lvalue: lvalue, rvalue: rvalue)

proc newUnary*(token: Token, value: Expr): Unary =
  Unary(kind: nkUnary, token: token, value: value)

proc newBlock*(token: Token, stmts: seq[Stmt]): Block =
  Block(kind: nkBlock, token: token, stmts: stmts)

proc newSymbol*(token: Token): Symbol =
  Symbol(kind: nkSymbol, token: token)

proc newExprStmt*(token: Token, expr: Expr): ExprStmt =
  ExprStmt(kind: nkExprStmt, token: token, expr: expr)

proc newDecl*(token: Token, typ: Type, mut: bool,
              decls: Table[string, tuple[token: Token, value: Expr]]): Decl =
  Decl(kind: nkDecl, token: token, typ: typ, mut: mut, decls: decls)

proc newDecl*(token: Token, typ: Type, mut: bool): Decl =
  newDecl(token, typ, mut,
    initTable[string, tuple[token: Token, value: Expr]]())

proc addDecl*(decl: Decl, name: Token, value: Expr) =
  decl.decls[name.lexeme] = (token: name, value: value)

proc addDecl*(decl: Decl, name: Token) =
  decl.decls[name.lexeme] = (token: name, value: nil)

proc getDeclValue*(decl: Decl, name: string): Expr =
  if name in decl.decls:
    result = decl.decls[name].value

proc getDeclToken*(decl: Decl, name: string): Token =
  if name in decl.decls:
    result = decl.decls[name].token

proc declEntries*(decl: Decl): seq[tuple[name: string, token: Token, value: Expr]] =
  # Tables do not preserve insertion order, so recover the source order.
  for name, entry in decl.decls:
    result.add((name: name, token: entry.token, value: entry.value))
  result.sort(proc(a, b: tuple[name: string, token: Token, value: Expr]): int =
    result = cmp(a.token.line, b.token.line)
    if result == 0:
      result = cmp(a.token.col, b.token.col)
    if result == 0:
      result = cmp(a.name, b.name)
  )

proc newBranch*(token: Token, cond: Expr, ifThen: Block,
                elifs: seq[tuple[cond: Expr, elifThen: Block]],
                elseThen: Block): Branch =
  Branch(kind: nkBranch, token: token, cond: cond, ifThen: ifThen,
         elifs: elifs, elseThen: elseThen)

proc newWhile*(token: Token, cond: Expr, body: Block): While =
  While(kind: nkWhile, token: token, cond: cond, body: body)

proc newBreak*(token: Token): Break =
  Break(kind: nkBreak, token: token)

proc newContinue*(token: Token): Continue =
  Continue(kind: nkContinue, token: token)

proc newFuncDecl*(token: Token, returnType: Type, mut: bool, arguments: seq[Decl],
                 body: Block): FuncDecl =
  FuncDecl(kind: nkFuncDecl, token: token, returnType: returnType, mut: mut,
           arguments: arguments, body: body)

proc newReturn*(token: Token, value: Expr): Return =
  Return(kind: nkReturn, token: token, value: value)

proc newTypeDecl*(token, operator: Token, typ: Type, body: Block): TypeDecl =
  TypeDecl(kind: nkTypeDecl, token: token, operator: operator, typ: typ,
           body: body)

proc newCall*(token: Token, value: Expr, arguments: seq[Expr]): Call =
  Call(kind: nkCall, token: token, value: value, arguments: arguments)

proc newAlloc*(token: Token, count: Expr, elemType: Type): Alloc =
  Alloc(kind: nkAlloc, token: token, count: count, elemType: elemType)

proc newArrayLit*(token: Token, elements: seq[Expr], elemType: Type,
                  hasElemType: bool): ArrayLit =
  ArrayLit(kind: nkArrayLit, token: token, elements: elements,
           elemType: elemType, hasElemType: hasElemType)

proc newArrayLit*(token: Token, elements: seq[Expr]): ArrayLit =
  newArrayLit(token, elements, Type(), false)

proc newArrayLit*(token: Token, elements: seq[Expr], elemType: Type): ArrayLit =
  newArrayLit(token, elements, elemType, true)

proc newIndex*(token: Token, target, index: Expr): Index =
  Index(kind: nkIndex, token: token, target: target, index: index)

proc newSlice*(token: Token, target, start, finish: Expr): SliceExpr =
  SliceExpr(kind: nkSlice, token: token, target: target, start: start,
            finish: finish)

proc newField*(token: Token, target: Expr, field: Token): Field =
  Field(kind: nkField, token: token, target: target, field: field)

proc newCast*(token: Token, value: Expr, typ: Type): Cast =
  Cast(kind: nkCast, token: token, value: value, typ: typ)

proc addElif*(s: var seq[tuple[cond: Expr, elifThen: Block]],
              cond: Expr, elifThen: Block) =
  s.add((cond: cond, elifThen: elifThen))

proc toStr*(expr: Expr): string

proc postfixBaseToStr(expr: Expr): string =
  if expr.kind in {nkBinary, nkUnary, nkAlloc, nkCast}:
    "(" & expr.toStr & ")"
  else:
    expr.toStr

proc binaryToStr(l, r: Expr, token: Token): string =
  let ls = if l.kind == nkBinary: "(" & l.toStr & ")" else: l.toStr
  let rs = if r.kind == nkBinary: "(" & r.toStr & ")" else: r.toStr
  ls & " " & token.lexeme & " " & rs

proc toStr*(expr: Expr): string =
  case expr.kind
  of nkNumber: $(Number(expr).value)
  of nkBool:   $Bool(expr).value
  of nkBinary: binaryToStr(Binary(expr).lvalue, Binary(expr).rvalue, expr.token)
  of nkUnary:
    let un = Unary(expr)
    let operand =
      if un.value.kind in {nkBinary, nkCast}: "(" & un.value.toStr & ")"
      else: un.value.toStr
    if un.token.kind in {tkNot, tkAddr}:
      un.token.lexeme & " " & operand
    else:
      un.token.lexeme & operand
  of nkSymbol: expr.token.lexeme
  of nkCall:
    let c = Call(expr)
    c.value.toStr & "(" & c.arguments.mapIt(it.toStr).join(", ") & ")"
  of nkAlloc:
    let a = Alloc(expr)
    let count =
      if a.count.kind == nkBinary: "(" & a.count.toStr & ")"
      else: a.count.toStr
    "alloc " & count & " of " & a.elemType.toStr
  of nkArrayLit:
    let a = ArrayLit(expr)
    "[" & a.elements.mapIt(it.toStr).join(", ") & "]" &
      (if a.hasElemType: " of " & a.elemType.toStr else: "")
  of nkIndex:
    let i = Index(expr)
    postfixBaseToStr(i.target) & "[" & i.index.toStr & "]"
  of nkSlice:
    let s = SliceExpr(expr)
    postfixBaseToStr(s.target) & "[" & s.start.toStr & ".." &
      s.finish.toStr & "]"
  of nkField:
    postfixBaseToStr(Field(expr).target) & "." & Field(expr).field.lexeme
  of nkCast:
    let c = Cast(expr)
    let base =
      if c.value.kind == nkBinary: "(" & c.value.toStr & ")"
      else: c.value.toStr
    base & " as " & c.typ.toStr
  else: ""

proc toStr*(stmt: Stmt): string =
  case stmt.kind
  of nkBlock:
    let b = Block(stmt)
    "{" & b.stmts.mapIt(it.toStr).join("; ") & "}"
  of nkExprStmt: ExprStmt(stmt).expr.toStr
  of nkDecl:
    let d = Decl(stmt)
    var parts: seq[string]
    for entry in d.declEntries:
      parts.add entry.name &
        (if entry.value != nil: " = " & entry.value.toStr else: "")
    d.typ.toStr & " " & parts.join(", ")
  of nkBranch:
    let b = Branch(stmt)
    var parts = @["if " & b.cond.toStr & " " & b.ifThen.toStr]
    for (c, t) in b.elifs:
      parts.add "elif " & c.toStr & " " & t.toStr
    if b.elseThen != nil:
      parts.add "else " & b.elseThen.toStr
    parts.join(" ")
  of nkWhile:
    let w = While(stmt)
    "while " & w.cond.toStr & " " & w.body.toStr
  of nkBreak: "break"
  of nkContinue: "continue"
  of nkFuncDecl:
    let f = FuncDecl(stmt)
    f.returnType.toStr & " " & f.token.lexeme &
      "(" & f.arguments.mapIt(it.toStr).join(", ") & ")" &
      (if f.body != nil: " " & f.body.toStr else: "")
  of nkReturn:
    let r = Return(stmt)
    "return" & (if r.value != nil: " " & r.value.toStr else: "")
  of nkTypeDecl:
    let d = TypeDecl(stmt)
    let target =
      if d.typ.kind == typeUser and d.typ.args.len > 0: d.typ.args[0].toStr
      else: d.typ.toStr
    "type " & d.token.lexeme & " " & d.operator.lexeme &
      (if d.body != nil: " " & d.body.toStr else: " " & target)
  of nkInvalid: ""
  else: ""
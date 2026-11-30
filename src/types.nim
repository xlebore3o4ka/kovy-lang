import std/[sequtils, strutils, hashes]

type
  TypeKind* = enum
    typeNumberLit
    typeBoolLit
    typeInt
    typeBool
    typeVoid
    typeError
    typeMutable
    typePtr
    typeSlice
    typeFunc
    typeUser
    typeStruct

  StructField* = object
    name*: string
    typ*: Type

  Type* = object
    name*: string
    args*: seq[Type]
    case kind*: TypeKind
    of typeFunc:
      funcReturnType*: ref Type
      funcArgTypes*: seq[Type]
    of typeStruct:
      fields*: seq[StructField]
    else: discard

proc newNumberLitType*: Type =
  Type(name: "numberLiteral", args: @[], kind: typeNumberLit)

proc newBoolLitType*: Type =
  Type(name: "boolLiteral", args: @[], kind: typeBoolLit)

proc newIntType*: Type =
  Type(name: "int", args: @[], kind: typeInt)

proc newBoolType*: Type =
  Type(name: "bool", args: @[], kind: typeBool)

proc newVoidType*: Type =
  Type(name: "void", args: @[], kind: typeVoid)

proc newErrorType*: Type =
  Type(name: "error", args: @[], kind: typeError)

proc newMutableType*(typ: Type): Type =
  Type(name: "mutable", args: @[typ], kind: typeMutable)

proc newPtrType*(typ: Type): Type =
  Type(name: "ptr", args: @[typ], kind: typePtr)

proc newSliceType*(typ: Type): Type =
  Type(name: "slice", args: @[typ], kind: typeSlice)

proc newFuncType*(returnType: Type, argTypes: seq[Type]): Type =
  var ret = new(Type)
  ret[] = returnType
  Type(name: "func", args: @[], kind: typeFunc,
       funcReturnType: ret, funcArgTypes: argTypes)

proc newUserType*(name: string, underlying: Type): Type =
  Type(name: name, args: @[underlying], kind: typeUser)

proc newUserPlaceholderType*(name: string): Type =
  ## A name-only nominal type used while parsing the declaration that defines
  ## it.  It lets `type User:` refer to `User` in its own fields.  The tracker
  ## replaces it with the full declaration as soon as the body is parsed.
  Type(name: name, args: @[], kind: typeUser)

proc newStructType*(fields: seq[StructField]): Type =
  Type(name: "", args: @[], kind: typeStruct, fields: fields)

proc toStr*(typ: Type): string =
  if typ.kind == typeUser:
    typ.name
  elif typ.kind == typeStruct:
    "struct {" & typ.fields.mapIt(it.name & ": " & it.typ.toStr).join(", ") & "}"
  elif typ.kind == typeFunc:
    var s = typ.funcReturnType[].toStr
    if typ.args.len > 0:
      s &= "[" & typ.args.mapIt(it.toStr).join(", ") & "]"
    var args: seq[string]
    for arg in typ.funcArgTypes:
      if arg.kind == typeMutable:
        args.add "mut " & arg.args[0].toStr
      else:
        args.add arg.toStr
    s &= "(" & args.join(", ") & ")"
    s
  elif typ.kind == typePtr:
    typ.args[0].toStr & "*"
  elif typ.kind == typeSlice:
    typ.args[0].toStr & "[]"
  elif typ.args.len == 0:
    typ.name
  else:
    typ.name & "[" & typ.args.mapIt(it.toStr).join(", ") & "]"

proc sameType*(a, b: Type): bool =
  if a.kind != b.kind:
    return false
  case a.kind
  of typeFunc:
    if a.funcArgTypes.len != b.funcArgTypes.len:
      return false
    if not sameType(a.funcReturnType[], b.funcReturnType[]):
      return false
    for i in 0 ..< a.funcArgTypes.len:
      if not sameType(a.funcArgTypes[i], b.funcArgTypes[i]):
        return false
  of typeStruct:
    if a.fields.len != b.fields.len:
      return false
    for i in 0 ..< a.fields.len:
      if a.fields[i].name != b.fields[i].name:
        return false
      if not sameType(a.fields[i].typ, b.fields[i].typ):
        return false
  of typeUser:
    # Nominal identity is the declaration name.  A placeholder (empty args)
    # and the full declaration must compare equal; otherwise a self-reference
    # would not fit its own type.
    return a.name == b.name
  else:
    if a.name != b.name:
      return false
  if a.args.len != b.args.len:
    return false
  for i in 0 ..< a.args.len:
    if not sameType(a.args[i], b.args[i]):
      return false
  return true

proc hash*(typ: Type): Hash =
  result = hash(ord(typ.kind))
  case typ.kind
  of typeFunc:
    result = result !& hash(typ.funcReturnType[])
    for t in typ.funcArgTypes:
      result = result !& hash(t)
  of typeStruct:
    for field in typ.fields:
      result = result !& hash(field.name)
      result = result !& hash(field.typ)
  of typeUser:
    # Must agree with `sameType`, which identifies nominal types by name only.
    return !$ (result !& hash(typ.name))
  else:
    result = result !& hash(typ.name)
  for t in typ.args:
    result = result !& hash(t)
  result = !$result

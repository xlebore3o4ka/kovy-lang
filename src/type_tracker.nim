import std/tables
import types
import parser/tokens

type
  TypeEntry* = object
    token*: Token
    typ*: Type

  TypeTracker* = ref object
    entries: Table[string, TypeEntry]

proc newTypeTracker*(): TypeTracker =
  TypeTracker(entries: initTable[string, TypeEntry]())

proc hasType*(self: TypeTracker, name: string): bool =
  name in self.entries

proc getType*(self: TypeTracker, name: string): Type =
  self.entries[name].typ

proc getTypeToken*(self: TypeTracker, name: string): Token =
  self.entries[name].token

proc defineType*(self: TypeTracker, name: string, token: Token,
                 typ: Type): bool =
  ## Registers a type name, keeping the declaration token for diagnostics.
  ## Returns false when the name is already defined.
  if name in self.entries:
    return false
  self.entries[name] = TypeEntry(token: token, typ: typ)
  true
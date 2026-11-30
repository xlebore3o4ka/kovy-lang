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

proc replaceType*(self: TypeTracker, name: string, token: Token, typ: Type) =
  ## Replaces an entry, typically a self-reference placeholder with the full
  ## declaration once its body has been parsed.
  self.entries[name] = TypeEntry(token: token, typ: typ)

proc removeType*(self: TypeTracker, name: string) =
  ## Removes an entry, typically a placeholder left behind by a failed
  ## declaration, so later declarations can reuse the name.
  self.entries.del(name)

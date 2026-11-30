# Type model internals

<!-- doc-id: INT-TYPES -->
<!-- status: current -->

<a id="INT-TYPES"></a>
Types are a value object declared in `src/types.nim`:

```nim
Type = object
  name: string
  args: seq[Type]
  case kind: TypeKind
  of typeFunc:
    funcReturnType: ref Type
    funcArgTypes: seq[Type]
  of typeStruct:
    fields: seq[StructField]
  else: discard

StructField = object
  name: string
  typ: Type
```

`funcReturnType` is a `ref Type` so a function type can be recursive in
principle; the parser does not construct recursive source types.

## Kinds

<a id="INT-TYPES-KINDS"></a>
### `TypeKind`

| Kind | Constructor | `name` | `args` | `toStr` |
|---|---|---|---|---|
| `typeNumberLit` | `newNumberLitType` | `numberLiteral` | empty | `numberLiteral` |
| `typeBoolLit` | `newBoolLitType` | `boolLiteral` | empty | `boolLiteral` |
| `typeInt` | `newIntType` | `int` | empty | `int` |
| `typeBool` | `newBoolType` | `bool` | empty | `bool` |
| `typeVoid` | `newVoidType` | `void` | empty | `void` |
| `typeError` | `newErrorType` | `error` | empty | `error` |
| `typeMutable` | `newMutableType(t)` | `mutable` | `[t]` | `mutable[t]` |
| `typePtr` | `newPtrType(t)` | `ptr` | `[t]` | `t*` |
| `typeSlice` | `newSliceType(t)` | `slice` | `[t]` | `t[]` |
| `typeFunc` | `newFuncType(ret, args)` | `func` | empty | `ret(arg, ...)` |
| `typeUser` | `newUserType(name, t)` | declared name | `[t]` | declared name |
| `typeStruct` | `newStructType(fields)` | empty | empty | `struct {a: int, ...}` |

`typeUser` is a nominal type. `name` is the declared type name and `args[0]`
is the underlying type. `typeStruct` is anonymous: its fields live in the
`typeStruct` branch, not in `args`.

`typeMutable` is used for mutable symbols, mutable parameters, mutable return
types, and mutable dereference results. It is not a general type qualifier on
pointee memory.

`typeError` is a recovery value. `fits` and `conversionCost` treat it as
compatible with everything; many sema procedures stop after receiving it.
`sameType` does **not** treat it specially: `typeError` equals only
`typeError`.

## Constructors

<a id="INT-TYPES-CONSTRUCTORS"></a>
### Constructors

- `newNumberLitType()` and `newBoolLitType()` are the types of literals before
  conversion.
- `newIntType()`, `newBoolType()`, `newVoidType()`, and `newErrorType()`
  return scalar kinds.
- `newMutableType(t)` wraps `t` in `args[0]`.
- `newPtrType(t)` wraps `t` in `args[0]`.
- `newSliceType(t)` wraps `t` in `args[0]`.
- `newFuncType(returnType, argTypes)` stores a deep copied return type under
  `funcReturnType` and the argument list under `funcArgTypes`. `args` is
  empty for function types.
- `newUserType(name, underlying)` stores the declared name in `name` and the
  underlying type in `args[0]`. It does not check that the name is unique.
- `newStructType(fields)` stores the field list in `fields` and leaves `name`
  and `args` empty.

## String form

<a id="INT-TYPES-TOSTR"></a>
### `toStr`

The function type branch prints:

```text
<return>[<args>](<function parameters>)
```

`args` is empty for parser-produced function types, so the bracketed part is
normally absent. If a function type had both `args` and `funcArgTypes`, the
bracket part would appear even though it has no source syntax.

Function parameter types print `mut T` when the argument type is
`typeMutable`. `typeUser` prints only its declared name. `typeStruct` prints
`struct {name: type, ...}` in field order. All other kinds with one argument
print `name[arg]`; pointer types are special-cased before that and print `T*`,
and slices print `T[]`.

Examples:

| Type | `toStr` |
|---|---|
| `newMutableType(newIntType())` | `mutable[int]` |
| `newPtrType(newIntType())` | `int*` |
| `newFuncType(newVoidType(), @[])` | `void()` |
| `newFuncType(newIntType(), @[newMutableType(newIntType())])` | `int(mut int)` |
| `newUserType("UserID", newIntType())` | `UserID` |
| `newStructType(@[StructField(name: "x", typ: newIntType())])` | `struct {x: int}` |

Sema diagnostics usually use `diagnosticTypeStr`, which prints the mutable
wrapper as `mut T` instead of `mutable[T]`.

## Equality and hashing

<a id="INT-TYPES-EQUALITY"></a>
### `sameType` and `hash`

`sameType(a, b)`:

1. Requires equal `kind`.
2. For function types, requires equal argument count, equal return type, and
   pairwise equal argument types.
3. For struct types, requires equal field count and pairwise equal field names
   and field types in order.
4. Otherwise requires equal `name`.
5. Requires equal `args` length and pairwise equal arguments.

It does not normalize mutable types, does not erase literal types, and does not
coerce pointers. `int` and `numberLiteral` are different types even though a
number literal fits `int`. A `typeUser` is nominal: the name and the underlying
type in `args[0]` must both match. Aliases never reach this comparison because
the parser stores the target type directly.

`hash` includes the kind, then the name for non-function, non-struct kinds,
then all `args`. For function types it includes the return type and argument
types instead of the name; for struct types it includes field names and types.
Equal types hash equally.

## Compatibility

<a id="INT-TYPES-FITS"></a>
### `fits`

`fits(actual, expected)` is defined in sema:

1. Either side `typeError` -> true.
2. Strip `typeMutable` from the actual side.
3. Strip `typeMutable` from the expected side.
4. If either side is `typeFunc`, `typePtr`, or `typeSlice`, return
   `sameType`. Slices do not convert to or from pointers.
5. Otherwise consult:

| Actual | Expected |
|---|---|
| `typeNumberLit` | `typeNumberLit`, `typeInt` |
| `typeInt` | `typeInt` |
| `typeBoolLit` | `typeBoolLit`, `typeBool` |
| `typeBool` | `typeBool` |

`typeVoid` matches nothing through this table. Void return compatibility is
handled by the return checker before `fits`.

`typeUser` and `typeStruct` have no entry in the fit sets, so they fit nothing
through this step. Aliases never appear here: the parser resolves them to their
target type.

## Conversion cost

<a id="INT-TYPES-COST"></a>
### `conversionCost`

- Either side `typeError` -> 0.
- Expected mutable: actual must be mutable; recurse inside.
- Actual mutable: recurse inside and add 1 if it succeeds.
- `sameType` -> 0.
- `fits` -> 1.
- Otherwise -> -1.

A literal-to-concrete conversion costs 1. A mutable-to-immutable conversion
costs 1 plus any inner conversion. Immutable-to-mutable is -1. Function
pointers and function types use exact `sameType`.

## Parser type tracking

<a id="INT-TYPES-TRACKER"></a>
### `TypeTracker`

`src/type_tracker.nim` defines the per-analysis type registry used by the
parser:

| Entry | Contents |
|---|---|
| `TypeEntry` | declaration `Token` and declared `Type` |
| `defineType(name, token, typ)` | inserts a new entry; returns false on a duplicate |
| `hasType(name)` | membership test |
| `getType(name)` | declared type |
| `getTypeToken(name)` | declaration token for diagnostics |

`newTypeTracker()` returns an empty registry. The parser registers names in
source order, so a type name is visible only after its declaration. The tracker
is not shared with sema yet; type declarations therefore have no semantic
effect.

## Coverage links

- User-facing type rules: [KOVY-TYPES](../language/types.md#KOVY-TYPES)
- Type declarations: [SYN-TYPE-DECL](../language/types.md#SYN-TYPE-DECL)
- User types: [SEM-TYPE-USER](../language/types.md#SEM-TYPE-USER)
- Struct types: [SEM-TYPE-STRUCT](../language/types.md#SEM-TYPE-STRUCT)
- `fits` table: [SEM-TYPE-FITS](../language/types.md#SEM-TYPE-FITS)
- Cost table: [SEM-TYPE-CONVERSION-COST](../language/types.md#SEM-TYPE-CONVERSION-COST)
- Compatibility reference: [REF-TYPE-COMPAT](../reference/type-compatibility.md#REF-TYPE-COMPAT)
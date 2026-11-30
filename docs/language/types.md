# Types

<!-- doc-id: KOVY-TYPES -->
<!-- status: current -->

<a id="KOVY-TYPES"></a>
Kovy has three source-level scalar types, pointer types, slice types, function
types, a contextual `mut` wrapper, and types introduced by `type` declarations.
Literal types and an error type are internal.

## Source type syntax

<a id="SYN-TYPE-SYNTAX"></a>
### Type syntax

```ebnf
type    = baseType { "*" | "[]"
                   | "(" [ typeArg { "," typeArg } [ "," ] ] ")" } ;
typeArg = [ "mut" ] type ;
baseType = "int" | "bool" | "void" | IDENT ;
```

`IDENT` is a type name introduced earlier by a `type` declaration. Names are
resolved by the parser, so a type must be declared before it is used and
there are no forward references. The parser also accepts function types as
`T(name)` and slices as `T[]`; see [SEM-TYPE-FUNC](#SEM-TYPE-FUNC) and
[SYN-TYPE-SLICE](#SYN-TYPE-SLICE).

Examples:

```kovy
int i
bool flag
void result
int* p
int** pp
int[] values
int[][] grid
int[]* pointerToSlice
int(bool) predicate
int(mut int, int) mutate
int(bool)* functionPointer
```

A `mut` after a declaration type is not part of the type expression; it marks
the symbol as mutable:

```kovy
int mut x = 1
int* mut p = alloc 1 of int
int[] mut values = [1, 2]
```

`mut` before a type is only used inside function type argument lists:
`int(mut int)`.

## Type declarations

<a id="SYN-TYPE-DECL"></a>
### `type` declarations

```ebnf
typeDecl = "type" IDENT ( "=" type | "as" type | ":" block ) ;
```

A `type` declaration introduces one type name:

```kovy
type UserID = int
type Flag as bool

type Point:
  int x
  int y
```

| Form | Parsed type | Meaning |
|---|---|---|
| `type X = T` | `typeUser(X, T)` | new nominal type with underlying type `T` |
| `type X as T` | `T` | alias; `X` is the same type as `T` |
| `type X:` plus declarations | `typeUser(X, typeStruct(fields))` | named wrapper over an anonymous struct |

<a id="SEM-TYPE-DECL"></a>
#### Registration and visibility

- The parser records the declared name, its type, and the declaration token in
  a per-analysis `TypeTracker` (`src/type_tracker.nim`). The token is used for
  diagnostics such as the "last declared" addinfo.
- The name becomes usable in type position only after the declaration has been
  parsed. There are no forward references.
- A declaration may appear at global scope or inside a block.
- Type names live in the parser's `TypeTracker`, separate from value and
  function scopes. A type name and a variable or function name may therefore
  share a spelling without a redeclaration error.
- A duplicate type name reports `ERR-errRedeclaration`. The addinfo points at
  the earlier declaration's file and line.
- The `:` form always parses a block. `type X: int x` is valid (one inline
  declaration); `type X: int` is not valid.
- A struct block accepts any declaration. Function declarations and nested
  `type` declarations are rejected with `ERR-errSyntax`; other declarations,
  including grouped names and `mut`, become fields in source order.

<a id="SYN-TYPE-USER"></a>
<a id="SEM-TYPE-USER"></a>
#### Nominal user types (`=`)

`type UserID = int` creates `typeUser` with `name = "UserID"` and
`args[0] = int`. The nominal name is the identity of the type: `sameType`
compares the name and the underlying type, and `toStr` prints `UserID`.
`fits` consults a fixed fit table that has no `typeUser` entry, so a nominal
type does not fit `int` (or any other type) through that table.

<a id="SYN-TYPE-ALIAS"></a>
<a id="SEM-TYPE-ALIAS"></a>
#### Aliases (`as`)

`type Flag as bool` creates no wrapper. The name maps directly to `bool`, so
`Flag` and `bool` are literally the same type and normal `bool` fitting rules
apply. Diagnostics print `bool`, not `Flag`.

<a id="SYN-TYPE-STRUCT"></a>
<a id="SEM-TYPE-STRUCT"></a>
#### Struct types (`:`)

The block of `type Point:` produces an anonymous `typeStruct` with a `fields`
sequence in source order. Each `StructField` stores the field name and its
`Type`. The declaration then wraps that anonymous type as
`typeUser("Point", typeStruct(...))`, so the only source-level name is the
nominal wrapper. `sameType` compares struct types structurally: equal field
count, names, and types in order. `toStr` prints
`struct {x: int, y: int}`.

The parser and type model implement all three forms. Semantic visitors do not
visit `TypeDecl` yet: the declaration itself has no sema or code-generation
effect, and an alias is simply erased to its target type.

## Primitive types

<a id="SEM-TYPE-INT"></a>
### `int`

<a id="SEM-TYPE-BOOL"></a>
### `bool`

<a id="SEM-TYPE-VOID"></a>
### `void`

- `int` is the only integer type. Arithmetic and comparisons operate on
  `int`; literals are converted to `int` when required.
- `bool` has literals `true` and `false` and the operators `not`, `and`, `or`,
  `==`, and `!=`.
- `void` is a function return type and may appear in function types. It has no
  value. A void function call is an expression of type `void` that may appear
  as an expression statement.
- The parser and sema accept a variable declared with type `void`; no value
  can initialize it, and generated Nim may reject it later. This is a current
  gap, not a supported value type.

## Internal type kinds

<a id="SEM-TYPE-INTERNAL"></a>
### Literal, mutable, error

The internal `TypeKind` enum is documented in
[INT-TYPES-KINDS](../internals/types.md#INT-TYPES-KINDS). The important parts:

- `typeNumberLit` is the type of an integer literal before a concrete type is
  required.
- `typeBoolLit` is the type of `true`/`false` before a concrete type is
  required.
- `typeMutable` wraps a type when a symbol is declared `mut`, a parameter is
  declared `mut`, or a function returns a mutable value.
- `typeError` is a recovery type produced after a failed check. It suppresses
  cascading errors in many places.

## Slice types

<a id="SYN-TYPE-SLICE"></a>
<a id="SEM-TYPE-SLICE"></a>
### `T[]`

A slice type is written with the `[]` suffix and has kind `typeSlice`. It holds
a length and a pointer to contiguous elements. Array literals produce `T[]`,
and pointer or slice ranges produce `T[]`. See
[KOVY-SLICES](slices.md#KOVY-SLICES) for fields, indexing, and bounds.

## Type compatibility

<a id="SEM-TYPE-FITS"></a>
### `fits`

`fits(actual, expected)` is the general assignment/return check:

1. If either type is `typeError`, the result is `true`.
2. `typeMutable` is stripped from the actual type and separately from the
   expected type.
3. If either type is a function, pointer, or slice, the result is `sameType`
   on the two types after stripping. Slices compare exactly; there is no
   implicit conversion between `T[]` and `T*`.
4. Otherwise, the result is membership in this table:

| Actual | Fits into |
|---|---|
| number literal | number literal, `int` |
| `int` | `int` |
| bool literal | bool literal, `bool` |
| `bool` | `bool` |
| anything else | nothing |

`void` does not fit `void` through this table; the return checker handles
void functions before reaching `fits`.

`typeUser` and `typeStruct` are not in the table, so `fits` returns false for
them, including a nominal type against itself. This is a current consequence of
the type model; aliases never reach this case because the parser stores the
target type directly. See [SEM-TYPE-USER](#SEM-TYPE-USER) and
[SEM-TYPE-STRUCT](#SEM-TYPE-STRUCT).

## Conversion cost

<a id="SEM-TYPE-CONVERSION-COST"></a>
### `conversionCost`

Overload resolution uses a numeric cost:

- `-1`: cannot convert.
- `0`: exact type match.
- `1`: accepted by `fits` (for example, number literal to `int`).
- Mutable actual to non-mutable expected: inner cost plus `1`.
- Expected mutable requires actual mutable; otherwise `-1`.

Examples:

| Actual | Expected | Cost |
|---|---|---|
| `int` | `int` | 0 |
| number literal | `int` | 1 |
| mutable `int` | `int` | 1 |
| mutable `int` | mutable `int` | 0 |
| `int` | mutable `int` | -1 |
| `bool` | `int` | -1 |

## `sameType`

<a id="SEM-TYPE-SAME"></a>
`sameType(a, b)` compares the kind, name, arguments, function return type, and
function argument types recursively. It does **not** consider a mutable type
equal to its inner type. Pointers are equal only when their pointee types are
equal. There are no implicit pointer conversions.

For `typeUser`, equality is nominal: names, underlying types, and arguments
must match. For `typeStruct`, equality is structural: the field count, names,
and types must match in order. Aliases are erased and compare as their target
type.

## Type strings in diagnostics

<a id="SEM-TYPE-STRINGS"></a>
`Type.toStr` produces strings such as:

- `int`, `bool`, `void`
- `int*`, `int**`
- `int(bool)`, `int(mut int, int)`
- `UserID` for a nominal user type
- `struct {x: int, y: int}` for a struct type
- `mutable[int]` for the internal mutable wrapper when printed through
  `Type.toStr`

Sema diagnostics often use `diagnosticTypeStr`, which prints a mutable wrapper
as `mut int` instead. Error pages record the exact message shape where it
matters.

## Literal typing

<a id="SEM-TYPE-LITERALS"></a>
- A declaration or return supplies an expected concrete type; a literal is
  checked against it with `fits`.
- Binary arithmetic produces `int`; comparison and boolean operators produce
  `bool`. The result of `1 + 2` is already `int`, not a literal type.
- An array literal infers its element type from the first element. A literal
  first element is converted to `int` or `bool`; a mutable element is read as
  its inner type.
- The unary `+` and `-` operators on a number literal produce `int`.

## Pointer and function types

<a id="SEM-TYPE-PTR"></a>
### Pointer types

`T*` is a pointer to `T`. Pointers may nest. Pointer equality is exact.
There is no implicit conversion from `int*` to `void*`, and `void*` is not a
concrete Nim type; it reaches `ERR-errNonConcreteType` in nimgen if sema
passes.

<a id="SEM-TYPE-FUNC"></a>
### Function types

`R(A, B)` is a function type returning `R` with argument types `A` and `B`.
A mutable parameter type is written `mut T` inside the type list. Function
types have no parameter names and no default values. A function value is a
closure in generated Nim; see [functions](functions.md#KOVY-FUNCTIONS).

## No implicit conversions

<a id="SEM-TYPE-NO-IMPLICIT"></a>
There is no implicit conversion between `int` and `bool`, between different
pointer types, or between different function signatures. Only
literal-to-concrete and mutable-to-immutable conversions are recognized by
`fits`/`conversionCost`.

The parser also accepts the explicit `expr as T` cast syntax (see
[SYN-EXPR-CAST](expressions.md#SYN-EXPR-CAST)), but cast semantics are not
implemented: `visit(Cast)` raises `ValueError("not implemented")`, so a
program containing `as` stops before lifetime analysis and code generation.
No cast produces a typed value today.

## Related pages

- [Declarations](declarations.md#KOVY-DECLARATIONS)
- [Expressions](expressions.md#KOVY-EXPRESSIONS)
- [Casts](expressions.md#SYN-EXPR-CAST)
- [Mutability](mutability.md#KOVY-MUTABILITY)
- [Pointers](pointers.md#KOVY-POINTERS)
- [Type compatibility table](../reference/type-compatibility.md#REF-TYPE-COMPAT)
- [Error catalogue](../errors/index.md#KOVY-ERRORS-INDEX)
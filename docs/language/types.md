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
resolved by the parser, so a type must be declared before it is used and there
are no forward references. The only exception is the body of a `type X:`
declaration, where `X` may refer to itself behind a pointer, slice, or function
type. The parser also accepts function types as `T(name)` and slices as `T[]`;
see [SEM-TYPE-FUNC](#SEM-TYPE-FUNC) and [SYN-TYPE-SLICE](#SYN-TYPE-SLICE).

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
| `type X:` plus fields | `typeUser(X, typeStruct(fields))` | nominal struct with its own fields |

<a id="SEM-TYPE-DECL"></a>
#### Registration and visibility

- The parser records the declared name, its type, and the declaration token in
  a per-analysis `TypeTracker` (`src/typeTracker.nim`). The token is used for
  diagnostics such as the "last declared" addinfo.
- The name becomes usable in type position only after the declaration has been
  parsed. There are no forward references, with one exception: a `type X:`
  body may refer to `X` itself through a pointer, slice, or function type.
- Type names are file-scoped in the parser. A declaration is permitted only at
  global scope; a `type` inside a function, branch, or loop reports
  `ERR-errTypeOutsideGlobal`. The parser has already registered the parsed name
  file-wide, so a rejected nested declaration can still leave its name known in
  later type positions, but the program is invalid.
- Sema tracks type names per lexical scope so it can diagnose collisions with
  variables and functions in the same scope. A type and a value with the same
  spelling in one scope report `ERR-errRedeclaration`. A value declaration in a
  nested scope may shadow an outer type name, as ordinary name scoping allows;
  a nested *type* declaration is rejected by the global-only rule above.
- A duplicate type name reports `ERR-errRedeclaration`. The addinfo points at
  the earlier declaration's file and line.
- Nimgen emits each valid type declaration as one Nim `type` declaration at its
  (necessarily global) statement position.
- The `:` form always parses a block. `type X: int x` is valid (one inline
  declaration); `type X: int` is not valid because `int` alone is not a field
  declaration.
- A struct body contains field declarations only. A `mut` field, a function
  declaration, and a nested `type` declaration report
  `ERR-errIllformedField`. A malformed declaration does not reserve its name.

<a id="SYN-TYPE-USER"></a>
<a id="SEM-TYPE-USER"></a>
#### Nominal user types (`=`)

`type UserID = int` creates `typeUser` with `name = "UserID"` and
`args[0] = int`. The nominal name is the identity of the type: `sameType`
compares the name, and `toStr` prints `UserID`. The underlying type is used for
representation and for explicit casts, not for implicit compatibility.

`fits` compares nominal types with `sameType`, so a nominal type fits itself but
not its underlying type or another nominal type with the same representation.
For example, `UserID a` followed by `UserID b = a` is valid, while
`UserID x = 1` and `int n = a` both report `ERR-errDoesNotFit`; write
`UserID x = 1 as UserID` and `int n = a as int`.

A `=` declaration inherits neither fields nor operations from its underlying
type. A nominal pointer cannot be dereferenced, a nominal slice cannot be
indexed or read through `.len`/`.data`, and nominal scalar values do not receive
arithmetic or comparison operators until cast back. A nominal struct declared
with `:` does expose its own fields.

<a id="SYN-TYPE-ALIAS"></a>
<a id="SEM-TYPE-ALIAS"></a>
#### Aliases (`as`)

`type Flag as bool` creates no wrapper. The name maps directly to `bool`, so
`Flag` and `bool` are literally the same type and normal `bool` fitting rules
apply. Diagnostics print `bool`, not `Flag`. An alias keeps the target's fields
and operations: `type Label as Point` can read and write `Point`'s fields.

<a id="SYN-TYPE-STRUCT"></a>
<a id="SEM-TYPE-STRUCT"></a>
#### Struct types (`:`)

The block of `type Point:` produces an anonymous `typeStruct` with a `fields`
sequence in source order. Each `StructField` stores the field name and its
`Type`. The declaration then wraps that anonymous type as
`typeUser("Point", typeStruct(...))`, so the only source-level name is the
nominal wrapper. `sameType` compares two anonymous struct types structurally:
equal field count, names, and types in order. `toStr` prints
`struct {x: int, y: int}`.

<a id="SEM-TYPE-FIELDS"></a>
#### Fields

A field is written as `type name`, optionally followed by a constant
initializer:

```kovy
type Point:
  int x
  int y = 0
```

- Grouped names share a field type: `int x, y`.
- Fields appear in source order. A duplicate field name reports
  `ERR-errRedeclaration`.
- A field of type `void` reports `ERR-errNonConcreteType`.
- `mut` belongs to the struct variable, not to the field. `S mut s` makes all
  fields of `s` writable; an ordinary `S s` makes all fields read-only.
- Fields are available through the declared struct type and through aliases
  (`as`) of it. A nominal `=` wrapper over a struct does not inherit its
  fields: `type Wrapper = Point` has no `x` field.
- Reading an unknown field, or reading a field from a nominal non-struct type,
  reports `ERR-errUnknownField`.
- Replacing a field writes the whole field value. For a slice field, struct
  mutability allows replacing the slice handle but not writing through it;
  writing through `s.data[i]` still requires a mutable slice.

Field mutation follows the variable: assigning `s.x` requires a mutable `s`.
Copying a struct copies all fields. There are no constructors or struct
literals in the source language.

<a id="SEM-TYPE-FIELD-DEFAULTS"></a>
#### Field defaults

A field initializer must be a constant expression: a literal, `+`, `-`, `not`,
constant arithmetic/comparison/boolean operators, or an `as` cast of a constant.
Anything else reports `ERR-errNotCompileTimeValue`. A constant initializer is
still checked against the field type and reports `ERR-errDoesNotFit` or
`ERR-errInvalidCast` as appropriate.

Nim has no per-field defaults for object types, so `nimgen` records the
constants and applies them when a variable of the struct type is declared
without an initializer:

```kovy
type Settings:
  int retries = 3
  bool verbose

Settings settings
```

Generated code initializes `settings` with `retries: 3`; fields without a
default keep their zero value (`0` or `false`). Defaults are applied
recursively to by-value struct fields whose own type has defaults. A source
initializer always wins: copying an existing struct does not reapply defaults.

<a id="SEM-TYPE-RECURSIVE"></a>
#### Recursive types

A struct may contain itself only through indirection. `User*`, `User[]`, and a
function type such as `User(User)` break the cycle. A by-value field such as
`User id` would require infinite storage and reports `ERR-errRecursiveType`:

```kovy
type User:
  User* next
  int value
```

A recursive pointer must be initialized before it is dereferenced. In
`User mut u`, `#u.next` reads through an uninitialized pointer; lifetime
analysis reports `ERR-errUnknownLifetime`. Set the pointer first:

```kovy
User mut u
u.next = addr u
```

<a id="SEM-TYPE-CASTS"></a>
#### Explicit casts

`expr as T` is the only way to cross a nominal boundary. Valid casts are:

- a nominal type to its underlying type, and its underlying type to the
  nominal type;
- a literal to a nominal type when the literal fits the underlying type;
- identical types, including aliases;
- pointer to pointer, with any pointee types;
- slice to slice, when the element types are identical;
- function to function, when the signatures are identical.

A cast crosses at most one nominal boundary. A cast to the same type is an
identity. Everything else, including `int as bool`, a different slice element
type, and either direction involving `void`, reports `ERR-errInvalidCast`.
Pointer and function casts are not memory-safe checks; they change the static
type only. See [SYN-EXPR-CAST](expressions.md#SYN-EXPR-CAST).

Nimgen emits a Nim `cast` with the target type and the operand for a real
boundary, and omits the cast when the source and target are already the same
type. The generated Nim type for a nominal `=` declaration is an alias, because
sema has already enforced every nominal distinction.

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
3. If either type is `typeUser`, the result is `sameType`, so a nominal type
   fits itself but not its underlying type or a different nominal type.
4. If either type is a function, pointer, or slice, the result is `sameType`
   on the two types after stripping. Slices compare exactly; there is no
   implicit conversion between `T[]` and `T*`.
5. Otherwise, the result is membership in this table:

| Actual | Fits into |
|---|---|
| number literal | number literal, `int` |
| `int` | `int` |
| bool literal | bool literal, `bool` |
| `bool` | `bool` |
| anything else | nothing |

`void` does not fit `void` through this table; the return checker handles
void functions before reaching `fits`. An anonymous `typeStruct` does not reach
the table because source declarations always use a nominal wrapper; a nominal
struct fits only the same nominal type. Aliases never reach the `typeUser`
case because the parser stores the target type directly. See
[SEM-TYPE-USER](#SEM-TYPE-USER) and [SEM-TYPE-STRUCT](#SEM-TYPE-STRUCT).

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

For `typeUser`, equality is nominal and uses the declared name only. A
name-only self-reference placeholder equals the full declaration of the same
name, so `User*` inside `type User:` can refer to the type being declared. The
underlying type never participates in equality. For `typeStruct`, equality is
structural: the field count, names, and types must match in order. Aliases are
erased and compare as their target type. `hash` follows the same rules as
`sameType`.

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
literal-to-concrete, mutable-to-immutable, and identical-type conversions are
recognized by `fits`/`conversionCost`. A nominal type fits itself but nothing
else; an alias is its target type.

Use an explicit `expr as T` cast to cross a nominal boundary, reinterpret a
pointer, or convert between identical slice or function types. See
[SEM-TYPE-CASTS](#SEM-TYPE-CASTS) and
[SYN-EXPR-CAST](expressions.md#SYN-EXPR-CAST). An invalid cast reports
`ERR-errInvalidCast`; there is no fallback to an unchecked conversion.

## Related pages

- [Declarations](declarations.md#KOVY-DECLARATIONS)
- [Expressions](expressions.md#KOVY-EXPRESSIONS)
- [Casts](expressions.md#SYN-EXPR-CAST)
- [Mutability](mutability.md#KOVY-MUTABILITY)
- [Pointers](pointers.md#KOVY-POINTERS)
- [Type compatibility table](../reference/type-compatibility.md#REF-TYPE-COMPAT)
- [Error catalogue](../errors/index.md#KOVY-ERRORS-INDEX)
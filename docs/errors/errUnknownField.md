# ERR-errUnknownField

<!-- doc-id: ERR-errUnknownField -->
<!-- kind: errUnknownField -->
<!-- status: emitted -->
<!-- phase: sema -->

<a id="ERR-errUnknownField"></a>
## Message

Locale key: `errUnknownField`.

```text
Type @c0 has no field @q1
```

| Placeholder | Meaning |
|---|---|
| `@c0` | target type before stripping mutability, via `diagnosticTypeStr` |
| `@q1` | field name as written after the dot |

No addinfo.

## Emitters

- `Sema.visit(Field)`: the target is a slice, but the field name is neither
  `data` nor `len`.
- `Sema.visit(Field)`: the target resolves to a nominal struct, but the field
  name is not declared in that struct.
- `Sema.visit(Field)`: the target is another type without fields, including a
  scalar, pointer, function, or nominal `=` wrapper over a non-struct type.

The diagnostic is attached to the field token. The target is visited first, so
an error-typed target returns before this check.

## Triggers

<a id="TRG-errUnknownField-slice-unknown"></a>
### TRG-errUnknownField-slice-unknown

<!-- expect-errors: errUnknownField -->
```kovy
int[] s = [1, 2]
int x = s.size
```

A slice exposes only `data` and `len`.

<a id="TRG-errUnknownField-pointer"></a>
### TRG-errUnknownField-pointer

<!-- expect-errors: errUnknownField -->
```kovy
int* p = alloc 1 of int
int n = p.len
```

Pointers have no fields. Use pointer arithmetic to reach the length if one is
tracked separately.

<a id="TRG-errUnknownField-scalar"></a>
### TRG-errUnknownField-scalar

<!-- expect-errors: errUnknownField -->
```kovy
int x = 1
int y = x.len
```

Scalars have no fields either.

<a id="TRG-errUnknownField-struct"></a>
### TRG-errUnknownField-struct

<!-- expect-errors: errUnknownField -->
```kovy
type Point:
  int x
Point p
int y = p.z
```

`Point` has an `x` field but no `z` field.

<a id="TRG-errUnknownField-nominal-wrapper"></a>
### TRG-errUnknownField-nominal-wrapper

<!-- expect-errors: errUnknownField -->
```kovy
type Point:
  int x
type Wrapper = Point
Wrapper w
int y = w.x
```

A `=` declaration is nominal and does not inherit the fields of its underlying
type. Only `type Wrapper as Point` exposes `Point`'s fields.

<a id="TRG-errUnknownField-pointer-struct"></a>
### TRG-errUnknownField-pointer-struct

<!-- expect-errors: errUnknownField -->
```kovy
type Point:
  int x
Point* p
int y = p.x
```

Field access does not dereference a pointer implicitly. Use `(#p).x`.

## Near misses

- `s.data` is accepted and has type `T*`.
- `s.len` is accepted and has type `int`.
- Both slice fields are read-only. Assigning either one is
  `ERR-errImmutableAssignment`, not this error.
- `#(s.data + i) = v` is accepted when `s` is a mutable slice.
- A declared struct field is accepted through the nominal struct or an `as`
  alias.
- A field on a mutable struct variable can be replaced: `Point mut p` followed
  by `p.x = 1`. On an immutable variable the same assignment reports
  `ERR-errImmutableAssignment`.

<!-- expect-errors: OK -->
```kovy
type Point:
  int x
type Alias as Point
Point p
int a = p.x
Alias q
int b = q.x
```

## Cascades

The expression returns `typeError`, suppressing an enclosing
`ERR-errDoesNotFit`. Only the first unknown field in one chain is reported.

## Tests

- `tests/tSlice.nim`: unknown fields, fields on pointers, and slice field
  immutability
- `tests/tSema.nim`: struct fields, unknown fields, and nominal field
  inheritance

## Related

- [KOVY-SLICES](../language/slices.md#KOVY-SLICES)
- [SEM-SLICE-FIELDS](../language/slices.md#SEM-SLICE-FIELDS)
- [SEM-TYPE-FIELDS](../language/types.md#SEM-TYPE-FIELDS)
- [ERR-errSubscriptTarget](errSubscriptTarget.md#ERR-errSubscriptTarget)
- [ERR-errImmutableAssignment](errImmutableAssignment.md#ERR-errImmutableAssignment)
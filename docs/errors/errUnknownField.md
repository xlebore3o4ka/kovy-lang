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

- `Sema.visit(Field)`: the target is not a slice. Fields are currently
  supported only for slices.
- `Sema.visit(Field)`: the target is a slice, but the field name is neither
  `data` nor `len`.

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

## Near misses

- `s.data` is accepted and has type `T*`.
- `s.len` is accepted and has type `int`.
- Both fields are read-only. Assigning either one is
  `ERR-errImmutableAssignment`, not this error.
- `#(s.data + i) = v` is accepted when `s` is a mutable slice.

## Cascades

The expression returns `typeError`, suppressing an enclosing
`ERR-errDoesNotFit`. Only the first unknown field in one chain is reported.

## Tests

- `tests/tSlice.nim`: unknown fields, fields on pointers, and field
  immutability

## Related

- [KOVY-SLICES](../language/slices.md#KOVY-SLICES)
- [SEM-SLICE-FIELDS](../language/slices.md#SEM-SLICE-FIELDS)
- [ERR-errSubscriptTarget](errSubscriptTarget.md#ERR-errSubscriptTarget)
- [ERR-errImmutableAssignment](errImmutableAssignment.md#ERR-errImmutableAssignment)
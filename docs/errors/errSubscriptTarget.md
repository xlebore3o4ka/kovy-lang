# ERR-errSubscriptTarget

<!-- doc-id: ERR-errSubscriptTarget -->
<!-- kind: errSubscriptTarget -->
<!-- status: emitted -->
<!-- phase: sema -->

<a id="ERR-errSubscriptTarget"></a>
## Message

Locale key: `errSubscriptTarget`.

```text
Cannot subscript a value of type @c0
```

| Placeholder | Meaning |
|---|---|
| `@c0` | target type before stripping mutability, via `diagnosticTypeStr` |

No addinfo.

## Emitters

- `Sema.visit(Index)`: after stripping one `typeMutable` wrapper, the target is
  not `typeSlice`.
- `Sema.visit(SliceExpr)`: after stripping one `typeMutable` wrapper, the
  target is neither `typeSlice` nor `typePtr`.

Index expressions are slice-only in Kovy. Pointers have no `[]` operator; use
`#(p + i)` for pointer dereference and `p[s..e]` for a pointer range.

The diagnostic is attached to the target expression, not to the bracket or the
index.

## Triggers

<a id="TRG-errSubscriptTarget-pointer-index"></a>
### TRG-errSubscriptTarget-pointer-index

<!-- expect-errors: errSubscriptTarget -->
```kovy
int* p = alloc 2 of int
int x = p[0]
```

A pointer is not a slice. `#(p + 0)` is the pointer form of the same access.

<a id="TRG-errSubscriptTarget-scalar-index"></a>
### TRG-errSubscriptTarget-scalar-index

<!-- expect-errors: errSubscriptTarget -->
```kovy
int mut x = 1
int y = x[0]
```

The mutable wrapper is stripped, leaving `int`, which is not subscriptable.

<a id="TRG-errSubscriptTarget-scalar-range"></a>
### TRG-errSubscriptTarget-scalar-range

<!-- expect-errors: errSubscriptTarget -->
```kovy
int mut x = 1
int[] s = x[0..1]
```

Ranges accept only slices and pointers.

## Near misses

- `s[i]` on any `T[]` is accepted.
- `s[a..b]` on a `T[]` is accepted.
- `p[a..b]` on a `T*` is accepted and returns `T[]`.
- `#(p + i)` is the accepted pointer element access.
- `s.data[i]` is rejected for the same reason: `s.data` has type `T*`.

## Cascades

The expression returns `typeError`. The target is visited first, so target
diagnostics precede this one. An invalid index or range bound is not checked
after the target fails.

## Tests

- `tests/tSlice.nim`: pointer indexing, scalar indexing, and scalar ranges
- `tests/tPtr.nim`: pointer arithmetic remains the pointer access form

## Related

- [KOVY-SLICES](../language/slices.md#KOVY-SLICES)
- [SYN-SLICE-INDEX](../language/slices.md#SYN-SLICE-INDEX)
- [ERR-errSubscriptType](errSubscriptType.md#ERR-errSubscriptType)
- [ERR-errUnknownField](errUnknownField.md#ERR-errUnknownField)
# ERR-errSliceAssignment

<!-- doc-id: ERR-errSliceAssignment -->
<!-- kind: errSliceAssignment -->
<!-- status: emitted -->
<!-- phase: sema -->

<a id="ERR-errSliceAssignment"></a>
## Message

Locale key: `errSliceAssignment`.

```text
Cannot assign to a slice view
  @c0 is a view of type @c1; assign its elements instead
```

| Placeholder | Meaning |
|---|---|
| `@c0` | left-side range expression via `Expr.toStr` |
| `@c1` | left-side slice type via `Type.toStr` |

No other addinfo.

## Emitters

- `Sema.visit(Binary)` with `tkEquals`: the left expression is an
  `nkSlice` range and its type is not `typeMutable`.

A range such as `s[a..b]` or `p[a..b]` constructs a temporary `T[]` view. The
view inherits write permission for its elements, but the view object itself is
not a storage location, so it cannot be the target of an assignment. See
[SYN-SLICE-RANGE](../language/slices.md#SYN-SLICE-RANGE) and
[SEM-SLICE-RULES](../language/slices.md#SEM-SLICE-RULES).

This is distinct from `ERR-errImmutableAssignment`, which covers immutable
lvalues such as fields and symbols. In particular, `s.data = p` and
`s.len = n` still emit `ERR-errImmutableAssignment`.

## Triggers

<a id="TRG-errSliceAssignment-slice-range"></a>
### TRG-errSliceAssignment-slice-range

<!-- expect-errors: errSliceAssignment -->
```kovy
int[] mut s = [1, 2]
int[] t = [3, 4]
s[0..2] = t
```

The mutable target makes `s[0..2]` writable as elements, but the range itself
is only a view. Write `s[0..2][0] = t[0]` instead.

<a id="TRG-errSliceAssignment-pointer-range"></a>
### TRG-errSliceAssignment-pointer-range

<!-- expect-errors: errSliceAssignment -->
```kovy
int* mut p = alloc 2 of int
int[] t = [3, 4]
p[0..2] = t
```

A pointer range has the same rule. The range conversion does not turn the
view into assignable storage.

## Near misses

- `int[] mut s` followed by `s = t` is accepted: a mutable slice variable can
  be rebound to another slice value.
- Rebinding an immutable `int[] s` with `s = t` is
  `ERR-errImmutableAssignment`; only a `mut` slice variable is assignable.
- `s[1..3][0] = 9` is accepted when `s` is mutable; the index selects an
  element of the view.
- `s[1..3][0] = 9` on an immutable `s` is `ERR-errImmutableAssignment`, not
  this error.
- `s.data = p` and `s.len = n` are `ERR-errImmutableAssignment`; fields have
  their own immutable-lvalue diagnostic.
- `s[0] = 5` on an immutable slice is `ERR-errImmutableAssignment`.

## Cascades

The right side is visited before this error is added, so a right-side
diagnostic can appear first. The assignment returns `typeError`; an enclosing
declaration does not add a fit error. No narrow error such as
`ERR-errImmutableAssignment` is added for the same node.

## Tests

- `tests/tSlice.nim`: whole sub-slice assignment, whole pointer-range
  assignment, mutable slice rebinding, and immutable slice rebinding

## Related

- [KOVY-SLICES](../language/slices.md#KOVY-SLICES)
- [SYN-SLICE-RANGE](../language/slices.md#SYN-SLICE-RANGE)
- [SEM-SLICE-RULES](../language/slices.md#SEM-SLICE-RULES)
- [ERR-errImmutableAssignment](errImmutableAssignment.md#ERR-errImmutableAssignment)
- [ERR-errSubscriptTarget](errSubscriptTarget.md#ERR-errSubscriptTarget)
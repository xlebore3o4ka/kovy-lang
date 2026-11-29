# ERR-errSubscriptType

<!-- doc-id: ERR-errSubscriptType -->
<!-- kind: errSubscriptType -->
<!-- status: emitted -->
<!-- phase: sema -->

<a id="ERR-errSubscriptType"></a>
## Message

Locale key: `errSubscriptType`.

```text
Cannot use a value of type @c0 as a subscript
```

| Placeholder | Meaning |
|---|---|
| `@c0` | index or range-bound type, via `diagnosticTypeStr` |

No addinfo.

## Emitters

- `Sema.visit(Index)`: the index does not fit `int`.
- `Sema.visit(SliceExpr)`: the start bound does not fit `int`.
- `Sema.visit(SliceExpr)`: the finish bound does not fit `int`.

The diagnostic is attached to the offending index or bound. The target must
already be a slice (or, for a range, a slice or pointer); target errors are
reported first.

## Triggers

<a id="TRG-errSubscriptType-bool-index"></a>
### TRG-errSubscriptType-bool-index

<!-- expect-errors: errSubscriptType -->
```kovy
int[] s = [1, 2]
int x = s[true]
```

A boolean is not an integer index.

<a id="TRG-errSubscriptType-bool-start"></a>
### TRG-errSubscriptType-bool-start

<!-- expect-errors: errSubscriptType -->
```kovy
int[] s = [1, 2]
int[] t = s[true..2]
```

The start bound must fit `int`.

<a id="TRG-errSubscriptType-bool-finish"></a>
### TRG-errSubscriptType-bool-finish

<!-- expect-errors: errSubscriptType -->
```kovy
int[] s = [1, 2]
int[] t = s[0..false]
```

The finish bound must fit `int`.

## Near misses

- Any expression that fits `int`, including a number literal or an `int`
  variable, is accepted.
- `void` bounds are rejected by this error when they reach the bound check.
- A non-slice target produces `ERR-errSubscriptTarget` before the bound is
  inspected.
- Bounds are a runtime concern: a valid `int` value outside the slice length
  is accepted by sema and raises `IndexDefect` or `RangeDefect` when run.

## Cascades

The expression returns `typeError`. For a range, the start bound is visited and
checked before the finish bound, so two invalid bounds produce one error.

## Tests

- `tests/tSlice.nim`: bool index and bool range bounds
- `tests/tSlice.nim`: runtime `IndexDefect` and `RangeDefect`

## Related

- [SYN-SLICE-INDEX](../language/slices.md#SYN-SLICE-INDEX)
- [SEM-SLICE-BOUNDS](../language/slices.md#SEM-SLICE-BOUNDS)
- [ERR-errSubscriptTarget](errSubscriptTarget.md#ERR-errSubscriptTarget)
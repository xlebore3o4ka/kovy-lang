# Lifetime analysis internals

<!-- doc-id: INT-LIFETIME -->
<!-- status: current -->

<a id="INT-LIFETIME"></a>
`src/visitors/lifetime.nim` implements a sound escape analysis for pointers,
slices, and closures. It runs after sema `finalize` and before nimgen. It may
reject a safe program when provenance cannot be proved; it must not accept a
reference that outlives the memory it views.

<a id="INT-LIFETIME-CELLS"></a>
## Abstract cells and owners

Concrete addresses are never modelled. Memory is a set of abstract cells, and
every cell records its owner:

| `CellRefKind` / `OwnerKind` | Meaning |
|---|---|
| `crCell` / `okGlobal` | a global cell, including top-level `alloc` and array-literal storage |
| `crCell` / `okFrame` | a local cell owned by function frame `f` |
| `crCaller` / `okCaller` | memory reached through parameter `index` of function `f` |

`CellInfo.aggregate` marks storage whose elements share one cell, such as an
`alloc` result or array-literal storage. Writes to any element are joined
instead of replacing the whole value.

`seedTarget(loc)` creates the cell a pointer variable points at. Global pointer
and slice variables are seeded in `buildGlobalEnv`, so their targets have
global ownership even though the pointer value is stored in a global slot.

<a id="INT-LIFETIME-VALUES"></a>
## Abstract values

A `Value` is what an expression may refer to:

| Field | Meaning |
|---|---|
| `cells` | concrete abstract cells |
| `funcs` | known function ids |
| `funcParams` | function values reached through a parameter |
| `callerContents` | symbolic contents of caller-owned memory |
| `captures` | cells captured by a closure |
| `unknown` | at least one pointer has unknown provenance |
| `funcsUnknown` | at least one function is unknown; use every matching signature |

`emptyValue()` means a scalar with no references. `unknownValue()` is the
conservative fallback for an unsupported expression.

<a id="INT-LIFETIME-SLICES"></a>
## Slices

Slices are reference values. `isReferenceType` returns true for `typePtr`,
`typeSlice`, and `typeFunc`, and `elementType` returns the pointee of a pointer
or the element type of a slice.

The provenance rules are:

| Expression | Abstract value |
|---|---|
| `s.data` | the provenance of `s` |
| `s.len` | empty (a scalar) |
| `s[i]` read | `deref(taint(s))`, after visiting the index |
| `s[i] = v` write | `taint(s)` is the destination storage |
| `s[a..b]` | the provenance of `s`, after visiting both bounds |

A slice parameter is seeded as caller-owned memory, like a pointer parameter.
A slice global is seeded as a global pointer and its target cell is global.
An array literal creates a frame-owned aggregate cell whose content is the
union of its elements' values.

`assignExprCells` walks `Index.target`/`Index.index`,
`SliceExpr.target`/`start`/`finish`, and `Field.target` so that every nested
expression is pre-assigned a cell before analysis.

<a id="INT-LIFETIME-SUMMARIES"></a>
## Function summaries

Each `FunctionInfo` stores a `FuncSummary`:

| Field | Meaning |
|---|---|
| `result` | values the function may return |
| `paramWrites` | values it may write through parameter `i` |
| `cellWrites` | values it may write into globals or captured ancestor cells |
| `invalidResult` | the result refers to a frame or unknown cell |
| `invalidWrites` | a write was already rejected; call sites suppress replay |

Summaries are computed to a fixpoint (`MaxSummaryIterations = 64`) because
nested functions and recursion can depend on one another. Call sites substitute
arguments for `crCaller` references and replay `paramWrites`/`cellWrites`.

A reference result is invalid when its value is unknown or contains a cell
owned by its own frame. Scalar results may carry a hidden frame-derived offset;
that is kept for pointer-difference laundering checks but is not by itself an
escape.

<a id="INT-LIFETIME-CHECKS"></a>
## Checks

<a id="INT-LIFETIME-CHECKS-RETURN"></a>
### Return

`analyzeReturn` rejects a reference value that contains a cell owned by the
current frame (`errReturnLocalPointer`). Sema also has a separate
mutable-symbol check (`errReturnDanglingMutable`); the lifetime check covers
ordinary pointers, slices, closures, `addr`, and array literals.

<a id="INT-LIFETIME-CHECKS-STORE"></a>
### Store

`storeValue`/`storeIntoCell` reject storing a frame-owned reference into a
destination that may outlive it (`errStoreLocalPointer`). The destination may
be a global, a caller-owned cell, a pointer target, or a field.

<a id="INT-LIFETIME-CHECKS-CALLS"></a>
### Calls and arguments

When a callee may keep a reference argument, passing a frame-owned value is
`errArgLifetimeEscape`. An unknown callee is treated conservatively: every
reference argument with unknown or frame/caller provenance is checked as if it
were kept.

Pointer arithmetic keeps the provenance of both operands, and pointer difference
returns an `int` that still carries a hidden offset. This prevents laundering a
local address through arithmetic and back into a pointer.

<a id="INT-LIFETIME-LIMITS"></a>
## Limits

- The model is one level deep for caller contents; deeper indirection becomes
  `unknown`.
- It is sound but not complete: safe programs may be rejected when provenance
  cannot be established.
- It does not model heap reclamation, null values, or aliasing beyond the
  abstract cell sets.
- Loop analysis iterates to a fixpoint and then re-runs once with diagnostics
  enabled.

## Implementation

- `src/visitors/lifetime.nim`: analyzer, summaries, and checks
- `tests/tLifetime.nim`: pointer, closure, and escape cases
- `tests/tSlice.nim`: slice returns, stores, and `.data` escapes

## Related

- [Pointer and slice semantics](../language/pointers.md#SEM-PTR-LIFETIME)
- [Slices](../language/slices.md#KOVY-SLICES)
- [Sema internals](sema.md#INT-SEMA)
- [Runtime helpers](runtime.md#INT-RUNTIME)
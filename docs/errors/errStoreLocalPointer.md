# ERR-errStoreLocalPointer

<!-- doc-id: ERR-errStoreLocalPointer -->
<!-- kind: errStoreLocalPointer -->
<!-- status: emitted -->
<!-- phase: lifetime -->

<a id="ERR-errStoreLocalPointer"></a>
## Message

Locale key: `errStoreLocalPointer`.

```text
Cannot store a reference to memory that does not outlive the destination
  The destination may outlive the referenced stack memory
```

The message has no placeholders; the addinfo is always present.

## Emitters

- `LifetimeAnalyzer.invalidStore` when the store is not mediated by a call.
- `LifetimeAnalyzer.storeIntoCell` for global cells, for cells of enclosing
  captured frames, and for caller-owned cells.

A direct assignment or declaration initializer is rejected when the destination
can outlive the stored reference and the value contains a cell owned by the
current or another live stack frame. Because addresses are never concrete, the
analysis does not try to prove that two frame allocations are distinct; it
rejects the store conservatively.

Stores that happen inside a callee are deferred in the function summary and
reported at the call site as
[ERR-errArgLifetimeEscape](errArgLifetimeEscape.md#ERR-errArgLifetimeEscape).
Unknown provenance is
[ERR-errUnknownLifetime](errUnknownLifetime.md#ERR-errUnknownLifetime).

## Triggers

<a id="TRG-errStoreLocalPointer-global-address"></a>
### TRG-errStoreLocalPointer-global-address

<!-- expect-errors: errStoreLocalPointer -->
```kovy
int* mut g = alloc 1 of int
void f():
  int mut x = 1
  g = addr x
```

The global pointer cell outlives `f`, but `addr x` points into `f`'s frame.

<a id="TRG-errStoreLocalPointer-global-function"></a>
### TRG-errStoreLocalPointer-global-function

<!-- expect-errors: errStoreLocalPointer -->
```kovy
void()* mut g = alloc 1 of void()
void f():
  void()* mut p = alloc 1 of void()
  g = p
```

A function pointer allocation is still frame-owned stack storage.

## Near misses

- Storing a global pointer into a global is accepted.
- Storing a caller pointer into a global is accepted: the caller owns the
  memory and can keep it alive.
- Storing a local pointer into a local cell of the same frame is accepted.
- Storing a local pointer through a pointer parameter is accepted when the
  destination is caller-owned local storage of the calling frame.
- Storing a non-reference scalar is never a lifetime error, even when its value
  came from an unknown pointer read.

## Cascades

During the summary pass a rejected store marks the summary as invalid instead of
reporting, so callers do not produce follow-up diagnostics. During the checking
pass the store reports once and does not update the destination cell.

## Tests

- `tests/tLifetime.nim`: global stores, function pointer stores, scalar stores

## Related

- [SEM-PTR-LIFETIME](../language/pointers.md#SEM-PTR-LIFETIME)
- [ERR-errReturnLocalPointer](errReturnLocalPointer.md#ERR-errReturnLocalPointer)
- [ERR-errArgLifetimeEscape](errArgLifetimeEscape.md#ERR-errArgLifetimeEscape)
- [ERR-errUnknownLifetime](errUnknownLifetime.md#ERR-errUnknownLifetime)
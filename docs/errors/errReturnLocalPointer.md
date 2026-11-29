# ERR-errReturnLocalPointer

<!-- doc-id: ERR-errReturnLocalPointer -->
<!-- kind: errReturnLocalPointer -->
<!-- status: emitted -->
<!-- phase: lifetime -->

<a id="ERR-errReturnLocalPointer"></a>
## Message

Locale key: `errReturnLocalPointer`.

```text
Cannot return a reference to memory that does not outlive the function
  The returned value points to stack memory owned by this call
```

The message has no placeholders; the addinfo is always present.

## Emitters

- `LifetimeAnalyzer.analyzeReturn` in `src/visitors/lifetime.nim`: the returned
  expression is a reference and its abstract value contains a cell owned by the
  current stack frame.

The analysis separates three owners:

| Owner | Meaning |
|---|---|
| global | top-level declarations and top-level `alloc`/array literals |
| frame `f` | locals, parameters, `alloc`, and array literals created in `f` |
| caller `f,i` | memory reached through parameter `i` of `f` |

`alloc` and array literals compile to `alloca`-style storage, so they are owned
by the frame that evaluates them. Returning any value that still contains such
a cell is rejected. The check runs on the function summary and is re-checked at
call sites after substitution, so a helper that returns its caller's pointer is
accepted.

Unknown provenance is reported as
[ERR-errUnknownLifetime](errUnknownLifetime.md#ERR-errUnknownLifetime) instead,
because the analysis cannot prove either safety or a concrete frame escape.

## Triggers

<a id="TRG-errReturnLocalPointer-alloc"></a>
### TRG-errReturnLocalPointer-alloc

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int* f():
  return alloc 1 of int
```

The allocation is owned by the frame of `f`.

<a id="TRG-errReturnLocalPointer-local"></a>
### TRG-errReturnLocalPointer-local

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int* f():
  int* a = alloc 4 of int
  return a
```

The local pointer `a` still contains the frame-owned allocation cell.

<a id="TRG-errReturnLocalPointer-array"></a>
### TRG-errReturnLocalPointer-array

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int[] f():
  return [1, 2, 3]
```

An array literal is also frame-owned stack storage. The literal produces a
slice, and the slice points into the frame that evaluated it.

<a id="TRG-errReturnLocalPointer-address"></a>
### TRG-errReturnLocalPointer-address

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int* f():
  int mut x = 1
  return addr x
```

`addr x` points into the frame of `f`.

<a id="TRG-errReturnLocalPointer-closure"></a>
### TRG-errReturnLocalPointer-closure

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int* f():
  int mut x = 1
  int* inner():
    return addr x
  return inner()
```

The nested function captures the frame cell of `x`. Its summary records the
captured cell, and the outer return still sees a frame-owned value.

<a id="TRG-errReturnLocalPointer-launder"></a>
### TRG-errReturnLocalPointer-launder

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int* launder(int* base):
  int mut local = 99
  int diff = addr local - base
  return base + diff
```

Pointer subtraction keeps the provenance of both operands. The `int diff`
carries the frame cell of `local`, so adding it back to `base` reconstructs a
pointer into the frame of `launder`.

<a id="TRG-errReturnLocalPointer-launder-helper"></a>
### TRG-errReturnLocalPointer-launder-helper

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int offset(int* base):
  int mut local = 99
  return addr local - base
int* f(int* base):
  return base + offset(base)
```

Scalar function results keep their hidden provenance through the call summary,
so returning the reconstructed pointer is still rejected.

## Near misses

- Returning the address of a global is accepted; the cell is global-owned.
- Returning a pointer parameter is accepted when the caller keeps ownership.
- Returning a scalar read through a pointer is not a reference and is never a
  lifetime error by itself. If it is later added to a pointer and that pointer
  escapes, the frame provenance is still reported.
- Returning a value with unknown provenance is
  [ERR-errUnknownLifetime](errUnknownLifetime.md#ERR-errUnknownLifetime), not
  this diagnostic.
- Returning a mutable local symbol directly is a separate sema rule:
  [ERR-errReturnDanglingMutable](errReturnDanglingMutable.md#ERR-errReturnDanglingMutable).

## Cascades

The summary pass records frame-owned results without reporting. The diagnostic
is emitted only during the checking pass, once per offending `return`. A callee
whose summary is already invalid is not re-checked at call sites.

## Tests

- `tests/tLifetime.nim`: return escapes, safe returns, closures
- `examples/rpn.kovy`: global buffers and dispatcher tables stay clean

## Related

- [SEM-PTR-LIFETIME](../language/pointers.md#SEM-PTR-LIFETIME)
- [ERR-errStoreLocalPointer](errStoreLocalPointer.md#ERR-errStoreLocalPointer)
- [ERR-errArgLifetimeEscape](errArgLifetimeEscape.md#ERR-errArgLifetimeEscape)
- [ERR-errUnknownLifetime](errUnknownLifetime.md#ERR-errUnknownLifetime)
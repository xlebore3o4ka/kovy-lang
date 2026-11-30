# ERR-errUnknownLifetime

<!-- doc-id: ERR-errUnknownLifetime -->
<!-- kind: errUnknownLifetime -->
<!-- status: emitted -->
<!-- phase: lifetime -->

<a id="ERR-errUnknownLifetime"></a>
## Message

Locale key: `errUnknownLifetime`.

```text
Cannot prove that this reference outlives its use
  The reference comes from memory with unknown provenance
```

The message has no placeholders; the addinfo is always present.

## Emitters

- `LifetimeAnalyzer.analyzeReturn` when the returned reference value is marked
  unknown.
- `LifetimeAnalyzer.invalidStore` when an unknown reference is stored into a
  destination that can outlive it.

Unknown provenance represents a reference whose origin the analysis did not
track. The main source is reading a pointer-typed slot that was never written,
for example the contents of a fresh `alloc` of a pointer type. Because the
analysis cannot prove that such a reference is safe, it rejects the escape
instead of guessing.

Unknown is separate from a known frame escape. A value whose provenance is
unknown and that is also frame-owned reports `errUnknownLifetime` first.

## Triggers

<a id="TRG-errUnknownLifetime-return"></a>
### TRG-errUnknownLifetime-return

<!-- expect-errors: errUnknownLifetime -->
```kovy
int* f():
  int** mut pp = alloc 1 of int*
  return #pp
```

The allocation holds an uninitialized `int*` slot, so `#pp` has unknown
provenance.

<a id="TRG-errUnknownLifetime-global-store"></a>
### TRG-errUnknownLifetime-global-store

<!-- expect-errors: errUnknownLifetime -->
```kovy
int* mut g = alloc 1 of int
void f():
  int** mut pp = alloc 1 of int*
  g = #pp
```

Storing the uninitialized pointer contents into a global cannot be proved safe.

<a id="TRG-errUnknownLifetime-argument"></a>
### TRG-errUnknownLifetime-argument

<!-- expect-errors: errUnknownLifetime -->
```kovy
int* mut g = alloc 1 of int
void keep(int* mut p):
  g = p
void f():
  int** mut pp = alloc 1 of int*
  keep(#pp)
```

The callee stores its argument into a global, and the argument has unknown
provenance.

<a id="TRG-errUnknownLifetime-recursive-field"></a>
### TRG-errUnknownLifetime-recursive-field

<!-- expect-errors: errUnknownLifetime -->
```kovy
type User:
  User* next
User mut u
#u.next = u
```

An uninitialized struct starts with a zero-valued pointer field. Reading
through it before assignment has unknown provenance, so lifetime analysis
rejects the use. Initialize the field first:

<!-- expect-errors: OK -->
```kovy
type User:
  User* next
User mut u
u.next = addr u
#u.next = u
```

## Near misses

- Reading a scalar through a pointer with unknown contents into a local cell is
  accepted; the local frame keeps the value until it is used.
- Storing that scalar into a global or caller-owned memory is rejected, because
  a later frame could turn the hidden provenance back into a pointer.
- A scalar with unknown provenance that is never reconstructed as a pointer can
  flow through local arithmetic and be returned by value.
- Reading a pointer parameter's pointee remains symbolic caller content and is
  handled by call-site substitution rather than marked unknown.
- Known frame-owned references are reported as
  [ERR-errReturnLocalPointer](errReturnLocalPointer.md#ERR-errReturnLocalPointer)
  or [ERR-errStoreLocalPointer](errStoreLocalPointer.md#ERR-errStoreLocalPointer).

## Cascades

Unknown values are reported at the first escape point. The analysis does not
mark the enclosing summary invalid merely because a value is unknown; the
summary remains usable, and callers substitute their real arguments to decide
whether the effect escapes.

## Tests

- `tests/tLifetime.nim`: unknown return, unknown store, unknown argument
- `tests/tLifetime.nim`: non-reference unknown values stay clean
- `tests/tLifetime.nim`: recursive struct field summaries and escapes

## Related

- [SEM-PTR-LIFETIME](../language/pointers.md#SEM-PTR-LIFETIME)
- [SEM-TYPE-RECURSIVE](../language/types.md#SEM-TYPE-RECURSIVE)
- [ERR-errReturnLocalPointer](errReturnLocalPointer.md#ERR-errReturnLocalPointer)
- [ERR-errStoreLocalPointer](errStoreLocalPointer.md#ERR-errStoreLocalPointer)
- [ERR-errArgLifetimeEscape](errArgLifetimeEscape.md#ERR-errArgLifetimeEscape)
# ERR-errArgLifetimeEscape

<!-- doc-id: ERR-errArgLifetimeEscape -->
<!-- kind: errArgLifetimeEscape -->
<!-- status: emitted -->
<!-- phase: lifetime -->

<a id="ERR-errArgLifetimeEscape"></a>
## Message

Locale key: `errArgLifetimeEscape`.

```text
The call may extend the lifetime of a reference beyond its memory
  Passing this value lets the callee keep a reference to stack memory
```

The message has no placeholders; the addinfo is always present.

## Emitters

- `LifetimeAnalyzer.invalidStore` when `viaCall = true`.
- `LifetimeAnalyzer.callEffects` after substituting a callee summary at a call
  site.

A callee summary records two deferred effects:

| Summary field | Meaning |
|---|---|
| `paramWrites` | a reference stored into a caller-owned pointer parameter |
| `cellWrites` | a reference stored into a captured cell of an enclosing frame |

At the call site the recorded values are substituted for the real arguments
and the store is repeated with the caller's cells. A store that was safe inside
the callee can therefore escape when the actual argument is local to the
caller. The diagnostic is attached to the call.

When the call target is unknown, or is a function pointer whose contents cannot
be narrowed to a may-call set, the analysis falls back to every function with a
matching signature. This is deliberately sound: an unknown callee may store its
argument, so a local argument is rejected. Assigning a concrete function to the
pointer narrows the may-call set and removes the false positive.

## Triggers

<a id="TRG-errArgLifetimeEscape-global-store"></a>
### TRG-errArgLifetimeEscape-global-store

<!-- expect-errors: errArgLifetimeEscape -->
```kovy
int* mut g = alloc 1 of int
void keep(int* mut p):
  g = p
void f():
  int mut x = 1
  int* mut q = addr x
  keep(q)
```

`keep` stores its parameter into a global. Substituted at the call site, the
call stores the caller's `addr x` into that global.

<a id="TRG-errArgLifetimeEscape-dispatcher"></a>
### TRG-errArgLifetimeEscape-dispatcher

<!-- expect-errors: errArgLifetimeEscape -->
```kovy
int* mut g = alloc 1 of int
void a(int* mut p):
  g = p
void(mut int*)* mut dispatch = alloc 1 of void(mut int*)
void call(int* mut p):
  (#dispatch)(p)
void f():
  int mut x = 1
  int* mut q = addr x
  #dispatch = a
  call(q)
```

The dispatcher is narrowed to `a`, whose summary escapes its argument.

<a id="TRG-errArgLifetimeEscape-unknown-dispatcher"></a>
### TRG-errArgLifetimeEscape-unknown-dispatcher

<!-- expect-errors: errArgLifetimeEscape -->
```kovy
int* mut g = alloc 1 of int
void a(int* mut p):
  g = p
void(mut int*)* mut dispatch = alloc 1 of void(mut int*)
void call(int* mut p):
  (#dispatch)(p)
void f():
  int mut x = 1
  int* mut q = addr x
  call(q)
```

No function is ever stored in `dispatch`, so its may-call set is unknown. The
analysis conservatively considers every matching function, including `a`.

## Near misses

- A callee that only reads through its parameter, or writes through it, is
  accepted.
- A callee that stores a caller pointer into a global is accepted, because the
  caller owns the memory.
- A dispatcher narrowed to a function with no escaping effects is accepted.
- Passing a global address or a caller pointer is accepted.
- Unknown argument provenance is
  [ERR-errUnknownLifetime](errUnknownLifetime.md#ERR-errUnknownLifetime), not
  this diagnostic.

## Cascades

If the callee summary already recorded an invalid result or write, the call
site skips its effects, so a single defect does not cascade into every caller.
Only reference-typed arguments are checked against an unknown callee.

## Tests

- `tests/tLifetime.nim`: summary substitution, call escapes, function pointers,
  unknown dispatchers

## Related

- [SEM-PTR-LIFETIME](../language/pointers.md#SEM-PTR-LIFETIME)
- [ERR-errReturnLocalPointer](errReturnLocalPointer.md#ERR-errReturnLocalPointer)
- [ERR-errStoreLocalPointer](errStoreLocalPointer.md#ERR-errStoreLocalPointer)
- [ERR-errUnknownLifetime](errUnknownLifetime.md#ERR-errUnknownLifetime)
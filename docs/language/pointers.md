# Pointers and allocation

<!-- doc-id: KOVY-POINTERS -->
<!-- status: current -->

<a id="KOVY-POINTERS"></a>
Kovy has C-like pointer syntax and stack allocation. Memory is not a managed
heap: `alloc` and array literals use `alloca`-style storage in generated Nim.

## Pointer type syntax

<a id="SYN-PTR-TYPE"></a>
### Pointer types

```ebnf
type = baseType { "*" | "(" ... ")" } ;
```

```kovy
int* p
int** pp
int(bool)* functionPointer
void()* dispatch
```

`T*` points to `T`. Pointer suffixes repeat. `void*` is syntactically valid
but is not a concrete Nim type; it reaches `ERR-errNonConcreteType` during
nimgen if sema accepts the surrounding program.

Pointer types are compared exactly by `sameType`. There is no implicit
conversion between `int*` and `bool*`, or between `T*` and `void*`.

## `alloc`

<a id="SYN-ALLOC"></a>
### Allocation forms

```ebnf
allocExpr = "alloc" type
          | "alloc" expression "of" type ;
```

```kovy
int* one = alloc int
int* many = alloc 4 of int
int** pointers = alloc 2 of int*
```

- The short form is parsed only when the next token is a type keyword (`int`,
  `bool`, `void`). It allocates one element.
- `alloc n of T` evaluates `n` and allocates `n` elements of `T`.
- The count must fit `int` (`ERR-errAllocCount`).
- The element type must not be `void` (`ERR-errAllocVoid`).
- Allocation is rejected inside a loop (`ERR-errAllocInLoop`). A branch does
  not leave a loop context; a nested function does.
- The result type is `T*`.
- The result does not grant write permission by itself.

<a id="SEM-PTR-ALLOC-MEMORY"></a>
### Allocation storage

Generated code calls `kovyRuntime.kovyAlloca((count) * sizeof(T))` and casts
the result to `ptr T`. Allocation is not zeroed in general. If `T` is a
function type, `kovyAllocaZeroed` is used because generated Nim closures are
touched during assignment and uninitialized function slots would be unsafe.

There is no `free`, `new`, or heap API. The storage lifetime is the enclosing
stack frame in the generated Nim program. The lifetime analysis rejects
returning, storing, or passing such storage where it can outlive its frame; see
[SEM-PTR-LIFETIME](#SEM-PTR-LIFETIME).

A global `alloc` is emitted at its source position in the generated top-level
block. It is still an `alloca`-style request, not a heap allocation. The
top-level frame spans the whole program, so the lifetime analysis treats
top-level allocations as global-owned and allows functions to return them.

## Dereference

<a id="SYN-PTR-DEREF"></a>
### `#expr`

`#` is a unary operator:

```kovy
int* mut p = alloc 1 of int
#p = 5
int x = #p
int** pp = addr p
int y = ##pp
```

Semantics:

- The operand is checked after stripping a mutable wrapper. It must be a
  pointer (`ERR-errDerefNonPointer`).
- The result is the pointee type.
- If the operand expression has `grantsWrite = true`, the result has a mutable
  type and can be assigned. Otherwise the result is immutable.
- Double dereference is written `##pp`.
- `#p()` parses as `#(p())` because postfix call binds tighter. Use `(#p)()`
  to call through a function pointer.

<a id="SEM-PTR-DEREF-GRANT"></a>
### Write permission through dereference

`#p` is writable only when `p` is a mutable pointer expression. `alloc` and
`addr` do not create write permission themselves.

<!-- expect-errors: errImmutableAssignment -->
```kovy
int* p = alloc 1 of int
#p = 5
```

<!-- expect-errors: OK -->
```kovy
int* mut q = alloc 1 of int
#q = 5
```

See [mutability](mutability.md#SEM-MUT-WRITE) for the complete
`grantsWrite` table.

## Address-of

<a id="SYN-PTR-ADDR"></a>
### `addr expr`

`addr expr` requires `expr` to have a mutable type. It returns a pointer to
the expression's type.

```kovy
int mut x = 1
int* p = addr x
int* mut q = addr x
int* fromDeref = addr #q
```

- `addr` of an immutable symbol, immutable dereference, `alloc`, array
  literal, or immutable call result is `ERR-errAddrFromImmutable`.
- The result pointer does **not** grant write permission. Bind it to a mutable
  pointer symbol to write through it.
- `addr` of a mutable-returning function call is accepted.
- `addr` of a dereference requires the dereferenced expression to be mutable:
  `addr #p` is rejected when `p` is immutable.

## Pointer arithmetic

<a id="SEM-PTR-ARITHMETIC"></a>
### Arithmetic

The following forms are accepted:

| Form | Result |
|---|---|
| `p + n` | same pointer type; `n` must fit `int` |
| `n + p` | same pointer type; `n` must fit `int` |
| `p - n` | same pointer type; `n` must fit `int` |
| `p - q` | `int`; both pointers must have the same type |

- `p + n` and `n + p` preserve `p`'s write permission.
- `p - n` preserves `p`'s write permission.
- `p - q` returns `int` and has no write permission.
- `int - ptr`, `ptr + ptr`, pointer comparisons, and pointer arithmetic with
  non-integer operands are `ERR-errBinaryMismatch`.
- The generated runtime scales offsets by `sizeof(T)`; see
  [INT-RUNTIME-PTR-ARITH](../internals/runtime.md#INT-RUNTIME-PTR-ARITH).

## Pointers and slices

<a id="SEM-PTR-SLICES"></a>
### Converting between pointers and slices

A pointer has no `[]` operator. Element access uses arithmetic and `#`:

```kovy
int* mut p = alloc 3 of int
#(p + 1) = 20
int second = #(p + 1)
```

A range turns a pointer into a slice:

```kovy
int* p = alloc 4 of int
int[] s = p[0..4]
```

A slice turns into a pointer through its `data` field:

```kovy
int[] s = [10, 20, 30]
int* p = s.data
```

The conversions are explicit and never implicit. `p[0]` on a pointer is
`ERR-errSubscriptTarget`; `int* p = [1, 2]` is `ERR-errDoesNotFit`. See
[KOVY-SLICES](slices.md#KOVY-SLICES).

## Function pointers

<a id="SEM-PTR-FUNCTION"></a>
### Function pointers

A pointer to a function type is written `ReturnType(ArgTypes)*`:

```kovy
void hello():
  int x = 1

void()* mut dispatch = alloc 1 of void()
#dispatch = hello
(#dispatch)()
```

`dispatch` has pointer type. `dispatch()` is not callable; dereference first.
`#dispatch()` means `#(dispatch())`, which is not the intended call. Parenthesize
the dereference: `(#dispatch)()`.

## Lifetime and aliasing

<a id="SEM-PTR-LIFETIME"></a>
### Lifetime analysis

After sema and `finalize`, the `lifetime` phase runs a sound escape analysis.
It prefers rejecting a safe program to accepting a dangling reference. A
pointer value is a set of abstract cells, and every cell has an owner:

| Owner | Source |
|---|---|
| global | top-level variables, globals, top-level `alloc` and array literals |
| frame `f` | locals, parameters, `alloc`, and array literals in `f` |
| caller `f,i` | memory reached through parameter `i` of `f` |

Slices are reference values too: a slice carries a pointer into its backing
storage. Creating a slice from an array literal, a pointer, or another slice
preserves that provenance, and `.data`/ranges propagate it. Returning a local
slice or storing one into longer-lived memory is rejected by the same rules.
See [INT-LIFETIME](../internals/lifetime.md#INT-LIFETIME).

A reference escapes when it is returned, stored where it can outlive its
storage, or passed to a callee that may keep it. The analysis then reports:

- [ERR-errReturnLocalPointer](../errors/errReturnLocalPointer.md#ERR-errReturnLocalPointer)
  for a returned frame-owned reference;
- [ERR-errStoreLocalPointer](../errors/errStoreLocalPointer.md#ERR-errStoreLocalPointer)
  for a frame-owned reference stored into global or longer-lived memory;
- [ERR-errArgLifetimeEscape](../errors/errArgLifetimeEscape.md#ERR-errArgLifetimeEscape)
  when a call lets a callee keep a local reference;
- [ERR-errUnknownLifetime](../errors/errUnknownLifetime.md#ERR-errUnknownLifetime)
  when provenance cannot be proved.

These programs are rejected:

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int* returnLocal():
  int* p = alloc 1 of int
  return p
```

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int* returnAddress():
  int mut x = 1
  return addr x
```

<!-- expect-errors: errStoreLocalPointer -->
```kovy
int* mut g = alloc 1 of int
void storeLocal():
  int mut x = 1
  g = addr x
```

These are accepted because the referenced memory outlives the function or the
use stays inside the caller's frame:

<!-- expect-errors: OK -->
```kovy
int mut g = 0
int* returnGlobal():
  return addr g
```

<!-- expect-errors: OK -->
```kovy
int* returnCaller(int* mut p):
  return p
```

<!-- expect-errors: OK -->
```kovy
int readLocal():
  int mut x = 1
  int* mut p = addr x
  return #p
```

Function summaries are computed to a fixpoint. A callee that stores its
argument is reported at the call site with the caller's actual value, so a
helper that only writes through its argument stays accepted while a local
argument passed to a storing helper is rejected. Function values use may-call
sets; an unknown target falls back to every function with a matching signature.

Arithmetic keeps the provenance of both operands, including pointer
differences. An `int` that came from subtracting a frame pointer is not a safe
laundering tool: if it is added back to a pointer and that pointer escapes, the
analysis still reports the frame escape. Scalar function results keep the same
hidden provenance through their summaries.

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int* launder(int* base):
  int mut local = 99
  int diff = addr local - base
  return base + diff
```

The analysis is conservative, not complete. It does not prove that two distinct
allocations are different, and unknown provenance is an error. It is not a
borrow checker and does not add region annotations or explicit lifetimes.

## Other current rules

<a id="SEM-PTR-RULES"></a>
- There is no null pointer literal, pointer comparison, pointer bounds
  checking, or pointer-to-integer cast syntax. Slice indexing and ranges are
  bounds-checked at runtime; pointer arithmetic is not.
- A `void*` value is not concrete for code generation; see
  [ERR-errNonConcreteType](../errors/errNonConcreteType.md#ERR-errNonConcreteType).
- Allocation inside a loop is rejected even when the allocation is conditional.
- Allocation in a nested function declared inside a loop is allowed.
- Pointer arithmetic on function pointers passes sema as ordinary pointer
  arithmetic; the generated Nim may reject it later.
- Pointer values are not automatically initialized. Uninitialized pointer
  variables are zero-initialized by generated Nim `var`, but the pointed-to
  allocation contents are not zeroed unless the element type is a function.

## Examples

<a id="EX-PTR-ALLOC-BASIC"></a>
<!-- expect-errors: OK -->
```kovy
int* mut p = alloc 2 of int
#p = 10
#(p + 1) = 20
int x = #(p + 1)
```

<a id="EX-PTR-READONLY"></a>
<!-- expect-errors: errImmutableAssignment -->
```kovy
int* p = alloc 1 of int
#p = 10
```

<a id="EX-PTR-ADDR-MUTABLE"></a>
<!-- expect-errors: OK -->
```kovy
int mut x = 1
int* mut p = addr x
#p = 2
```

<a id="EX-PTR-ESCAPE-REJECTED"></a>
<!-- expect-errors: errReturnLocalPointer -->
```kovy
int* f():
  int* p = alloc 1 of int
  return p
```

## Diagnostics

- [ERR-errAllocCount](../errors/errAllocCount.md#ERR-errAllocCount)
- [ERR-errAllocVoid](../errors/errAllocVoid.md#ERR-errAllocVoid)
- [ERR-errAllocInLoop](../errors/errAllocInLoop.md#ERR-errAllocInLoop)
- [ERR-errDerefNonPointer](../errors/errDerefNonPointer.md#ERR-errDerefNonPointer)
- [ERR-errAddrFromImmutable](../errors/errAddrFromImmutable.md#ERR-errAddrFromImmutable)
- [ERR-errImmutableAssignment](../errors/errImmutableAssignment.md#ERR-errImmutableAssignment)
- [ERR-errBinaryMismatch](../errors/errBinaryMismatch.md#ERR-errBinaryMismatch)
- [ERR-errSubscriptTarget](../errors/errSubscriptTarget.md#ERR-errSubscriptTarget)
- [ERR-errUnknownField](../errors/errUnknownField.md#ERR-errUnknownField)
- [ERR-errNonConcreteType](../errors/errNonConcreteType.md#ERR-errNonConcreteType)
- [ERR-errReturnDanglingMutable](../errors/errReturnDanglingMutable.md#ERR-errReturnDanglingMutable)
- [ERR-errReturnLocalPointer](../errors/errReturnLocalPointer.md#ERR-errReturnLocalPointer)
- [ERR-errStoreLocalPointer](../errors/errStoreLocalPointer.md#ERR-errStoreLocalPointer)
- [ERR-errArgLifetimeEscape](../errors/errArgLifetimeEscape.md#ERR-errArgLifetimeEscape)
- [ERR-errUnknownLifetime](../errors/errUnknownLifetime.md#ERR-errUnknownLifetime)

## Tests

- `tests/tPtr.nim`: pointer types, alloc, dereference, write permission,
  `addr`, pointer arithmetic, function pointers, runtime names
- `tests/tLifetime.nim`: escape analysis, call summaries, closures, function
  pointers, unknown provenance
- `tests/tSema.nim`: array literals and loop context
- `tests/tSlice.nim`: pointer ranges, `data`, and slice bounds
- `examples/rpn.kovy`: global buffers, pointer arithmetic, function pointers
- `examples/ticTacToe.kovy`: global matrices and scalar reads through pointers
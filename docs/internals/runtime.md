# Runtime helpers

<!-- doc-id: INT-RUNTIME -->
<!-- status: current -->

<a id="INT-RUNTIME"></a>
`src/syskovy.nim` is imported by generated Nim as `kovyRuntime`. It supplies
pointer arithmetic, stack allocation, the array-literal macro, slice helpers,
and the runtime implementations of built-in functions. The only Kovy-visible
predefined functions are the built-ins documented in
[KOVY-BUILTINS](../language/builtins.md#KOVY-BUILTINS).

## Pointer arithmetic

<a id="INT-RUNTIME-PTR-ARITH"></a>
### Pointer arithmetic

Four overloads are defined:

```nim
proc `+`*[T](p: ptr T, n: int): ptr T
proc `+`*[T](n: int, p: ptr T): ptr T
proc `-`*[T](p: ptr T, n: int): ptr T
proc `-`*[T](a, b: ptr T): int
```

The first three cast the pointer to `int`, add or subtract `n * sizeof(T)`,
and cast back. The difference overload subtracts the integer addresses and
divides by `sizeof(T)` using Nim `div`.

Consequences:

- Offsets are scaled by the pointee size.
- Pointer difference returns an element count, not a byte count.
- There is no bounds check, null check, alignment check, or overflow check.
- Arithmetic on pointers to function types is accepted by the overload if Nim
  can instantiate it; sema does not reject it. The arithmetic is expressed in
  bytes of the Nim closure/pointer representation.
- The runtime does not define pointer comparison operators.

Generated Kovy `p + n`, `n + p`, `p - n`, and `p - q` rely on these overloads.

## Stack allocation

<a id="INT-RUNTIME-ALLOCA"></a>
### `kovyAlloca`

```nim
template kovyAlloca*(size: int): pointer =
  kovyAllocaC(csize_t(size))
```

`kovyAllocaC` imports the platform alloca function:

| Compiler define | Import |
|---|---|
| `vcc` | `_alloca` from `<malloc.h>` |
| `gcc` or `clang` | `__builtin_alloca` from `<alloca.h>` |
| otherwise | `alloca` from `<alloca.h>` |

The storage is stack storage for the current function invocation. It is not
heap memory and is not freed by Kovy. The compiler does not ensure that a
pointer to it stays inside the frame.

`kovyAlloca` does not zero memory. Kovy `alloc` uses it for non-function
element types, so allocated integer/bool/pointer contents are unspecified
until written. Variables themselves are initialized by generated Nim `var`.

<a id="INT-RUNTIME-ALLOCA-ZEROED"></a>
### `kovyAllocaZeroed`

```nim
template kovyAllocaZeroed*(size: int): pointer =
  block:
    let kovyZeroSize = size
    let kovyZeroPtr = kovyAlloca(kovyZeroSize)
    zeroMem(kovyZeroPtr, kovyZeroSize)
    kovyZeroPtr
```

It allocates with `kovyAlloca` and zeroes the bytes. Kovy uses it for arrays
and for `alloc` whose element type is a function type.

## Array literal helper

<a id="INT-RUNTIME-ARRAYLIT"></a>
### `kovyArrayLit`

```nim
macro kovyArrayLit*(count: static int, T: untyped,
                    values: varargs[untyped]): untyped
```

Expansion outline:

1. Allocate a zeroed `array[count, T]` with `kovyAllocaZeroed`.
2. Assign each value to its typed slot in source order.
3. Cast the array pointer to `ptr T` and yield it.

The zeroing and typed-slot assignment exist because Nim function values are
closures and ARC/ORC may inspect the previous slot value during assignment.
Passing a plain Nim array literal would not perform closure conversion for
top-level procs in the same way.

For an empty literal the macro emits no element assignments and returns a
pointer to zero-sized storage. The generated `array[0, T]` has the usual Nim
zero-length-array representation; the pointer is not guaranteed to be
dereferenceable.

The macro still returns `ptr T`. Nimgen wraps that result in `kovySlice` so
the Kovy expression has type `T[]`.

## Slices

<a id="INT-RUNTIME-SLICES"></a>
### Slice helpers

```nim
type KovySlice*[T] = object
  len*: int
  data*: ptr T

proc kovySlice*[T](data: ptr T, len: int): KovySlice[T]
proc kovyIndex*[T](s: KovySlice[T], i: int): ptr T
proc kovySliceRange*[T](p: ptr T, start, finish: int): KovySlice[T]
proc kovySliceRange*[T](s: KovySlice[T], start, finish: int): KovySlice[T]
```

- `kovySlice` stores the pointer and the length. It does not copy storage.
- `kovyIndex` returns `s.data + i` after checking `0 <= i < s.len`. A failure
  raises Nim `IndexDefect`.
- The pointer `kovySliceRange` checks `start >= 0` and `finish >= start`; it
  has no upper bound because a pointer has no length. A failure raises Nim
  `RangeDefect`.
- The slice `kovySliceRange` additionally checks `finish <= s.len`. A failure
  raises Nim `RangeDefect`.

The size of `KovySlice[T]` is a length plus one pointer. It is a value type in
Nim, but Kovy lifetime analysis treats it as a reference because `data` points
into storage whose owner must outlive the slice.

## Built-in functions

<a id="INT-RUNTIME-BUILTINS"></a>
### Built-in functions

The runtime procedures are referenced directly by generated code, so each name
must be unique. The registry in `src/builtins.nim` is the source of truth.

| Runtime procedure | Signature | Behavior |
|---|---|---|
| `kovyPrintlnInt` | `proc (value: int)` | `echo value` |
| `kovyPrintlnBool` | `proc (value: bool)` | `echo value` |
| `kovyAssert` | `proc (cond: bool)` | On false, writes `assertion failed` to standard error and calls `quit(1)`. |

`println` writes to standard output. `assert(false)` is the only built-in that
terminates the process; it does not raise a Nim exception. See
[KOVY-BUILTINS](../language/builtins.md#SEM-BUILTINS-REGISTRY).

## Import exclusions

<a id="INT-RUNTIME-IMPORT"></a>
### Import exclusions

Nimgen emits:

```nim
import "<path>/src/syskovy" as kovyRuntime except kovyAlloca, kovyAllocaZeroed, kovyArrayLit
```

For `kovy emit`, the import is `./syskovy` because the runtime is written next
to the generated file.

The helper calls are qualified as `kovyRuntime.<name>`. The exclusions ensure
the unqualified macro/template names are not visible at the generated program's
top level. User symbols that collide with runtime or module names are also
prefixed by `normSym`; see
[INT-NIMGEN-NAMES](nimgen.md#INT-NIMGEN-NAMES).

## Limits

<a id="INT-RUNTIME-LIMITS"></a>
- No heap allocation, `free`, reference counting API, or garbage collector
  control is exposed to Kovy.
- Slice indexing and slicing perform bounds checks and raise Nim
  `IndexDefect`/`RangeDefect`. `assert(false)` is the only other terminating
  runtime path. There is no null check or pointer bounds check.
- Stack exhaustion from large or repeated alloca is not detected by Kovy.
- Alloca in a loop is rejected by sema, but this is a source rule, not a
  runtime guarantee.
- The generated program is ordinary Nim; Nim runtime behaviour applies after
  Kovy's checks.

## Implementation

- `src/syskovy.nim`: all helpers
- `src/builtins.nim`: built-in signatures and runtime names
- [INT-NIMGEN-MEMORY](nimgen.md#INT-NIMGEN-MEMORY): how helpers are called
- [INT-NIMGEN-SLICES](nimgen.md#INT-NIMGEN-SLICES): slice lowering
- [SEM-PTR-ALLOC-MEMORY](../language/pointers.md#SEM-PTR-ALLOC-MEMORY):
  user-facing allocation behaviour
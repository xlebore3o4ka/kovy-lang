# Nim generation internals

<!-- doc-id: INT-NIMGEN -->
<!-- status: current -->

<a id="INT-NIMGEN"></a>
`src/visitors/nimgen.nim` converts a sema-annotated AST into Nim source. It
does not compile or run that source. It shares the `ErrorContext` and can add
`errNonConcreteType`.

## Generated-name encoding

<a id="INT-NIMGEN-NAMES"></a>
### Name encoding

Kovy identifiers are encoded so that they cannot collide with Nim syntax and
so that case/underscore distinctions survive Nim's identifier rules.

For every character in a source name, `encChar` produces:

| Character | Encoding |
|---|---|
| `_` | `zu` |
| `z` | `zz` |
| digit | `z` + digit |
| uppercase ASCII | `zc` + lowercase character |
| other | the character unchanged |

`encodeIdent` concatenates these pieces. Examples:

| Kovy name | Encoded |
|---|---|
| `value` | `value` |
| `my_value` | `myzuvalue` |
| `z` | `zz` |
| `x1` | `xz1` |
| `FooBar` | `zcfoozcbar` |

`normSym` then:

1. Computes `identKey`, which removes underscores and lowercases every
   character after the first.
2. If that key equals one of `kovyRuntime`, `kovyAlloca`,
   `kovyAllocaZeroed`, `kovyArrayLit`, `syskovy`, or any runtime procedure in
   the built-in registry, prefixes the encoded name with one literal `z`.
3. If the resulting encoded name is a Nim keyword, wraps it in backticks.

The runtime prefix cannot collide with normal encoding: an input `z` always
becomes `zz`, so a regular encoded name cannot begin with `zk`.

Global functions are mangled as:

```text
encodeIdent(sourceName) & "za" & overloadId
```

The id starts at 1. Nested functions have id 0 and use `normSym` instead.
Function values and direct calls use the mangled name when
`resolvedOverloadId > 0`. A built-in overload keeps `overloadId = 0` but sets
`resolvedBuiltin` to its 1-based registry id; that field selects
`kovyRuntime.<runtime>` instead of a mangled user name.

## Declarations and functions

<a id="INT-NIMGEN-EMIT"></a>
### Emission

`emit` prepends an import and wraps the whole program:

```nim
import "<syskovyPath>" as kovyRuntime except kovyAlloca, kovyAllocaZeroed, kovyArrayLit

block:
  ...
```

The path is backslash-normalized to `/`. `syskovyPath` defaults to
`src/syskovy` relative to the nimgen source file. `kovy emit` passes
`./syskovy` so the generated file imports the runtime written next to it.

Statements:

| Kovy | Nim |
|---|---|
| initialized immutable declaration | `let name: T = value` |
| mutable or uninitialized declaration | `var name: T[ = value]` |
| uninitialized immutable struct with defaults | `let name: T = T(field: default, ...)` |
| multiple declarations in one group | separated by `; ` |
| `type X = T` / `type X as T` | `type X = T` |
| `type X:` | `type X = object` with indented fields |
| assignment expression statement | `lhs = rhs` (no parentheses or `discard`) |
| non-void expression statement | `discard expr` |
| void call statement | call without `discard` |
| `if`/`elif`/`else` | Nim `if`/`elif`/`else` blocks |
| `while` | Nim `while` block |
| `break`, `continue`, `return` | matching Nim statements |
| global/nested function | Nim `proc`, with generated name |

A function body uses ` =` as the block marker. A bodyless function emits only
the `proc` signature, which is a Nim forward declaration. A block normally
emits `:`; nested blocks use indentation.

`visit(Block)` appends `;` after simple statements and a newline after
`Branch`, `While`, `FuncDecl`, and `TypeDecl`. This produces valid Nim for
well-formed ASTs but is not a pretty-printer; exact whitespace is an
implementation detail.

## Calls and assignment

<a id="INT-NIMGEN-CALLS"></a>
### Calls

A direct call to a resolved global overload prints the mangled callee name.
Otherwise it prints the callee expression. Arguments are comma-separated in
source order. Calls are always emitted with parentheses.

A resolved built-in ignores the ordinary callee path and emits
`kovyRuntime.<runtime>`, for example `kovyRuntime.kovyPrintlnInt(1)`. A
first-class built-in is emitted through the same `Symbol` path, so
`void(int) f = println` produces a direct reference to
`kovyRuntime.kovyPrintlnInt`. Each overload has a unique runtime name in
`src/builtins.nim`; this is why the two `println` overloads map to different
Nim procedures rather than one Nim overload set.

`#p()` is parsed as `#(p())`, so code generation follows that AST. To call a
function pointer, the source must write `(#p)()`, which emits `(p)[]()`.

<a id="INT-NIMGEN-ASSIGN"></a>
### Assignment

An assignment expression is emitted as `(lhs = rhs; lhs)`. Binary operands are
parenthesized when they are themselves binary.

If the left side is a call, nimgen uses a temporary to evaluate the call once:

```nim
(block:
  let `kovy tmp 0` = addr callee(...)
  `kovy tmp 0`[] = rhs
  `kovy tmp 0`[])
```

Temporary names are backticked and use a per-Nimgen counter.

A top-level assignment statement is special-cased to omit the surrounding
parentheses and returned value: it emits `lhs = rhs`.

## Types

<a id="INT-NIMGEN-TYPES"></a>
### Nim type mapping

| Kovy | Nim |
|---|---|
| `int` | `int` |
| `bool` | `bool` |
| `void` | `void` |
| `mut T` | `var T` in parameter/return position |
| `T*` | `ptr T` |
| `T[]` | `kovyRuntime.KovySlice[T]` |
| `func*` | `ptr (proc (...): ...)` |
| `R(A, B)` function type | `proc (a0: A, a1: B): R` |
| mutable function argument | `aN: var A` |
| `typeUser` | `normSym(declared name)` |
| `typeStruct` field | encoded field name and mapped field type |

Function types use synthetic parameter names `a0`, `a1`, and so on. They are
closures in Nim; the Kovy type has no environment type.

<a id="INT-NIMGEN-TYPEDECL"></a>
### Type declarations

`visit(TypeDecl)` emits PascalCase-encoded names through the same `normSym`
path as values. The compiler's nominal distinctions are already enforced by
sema, so generated Nim does not need a `distinct` type:

| Kovy | Nim |
|---|---|
| `type UserID = int` | `type zcuserzcizcd = int` |
| `type Flag as bool` | `type zcflag = bool` |
| `type Point:` with fields | `type zcpoint = object` plus indented fields |

For `=`, nimgen unwraps `typeUser` to its underlying type and emits an alias.
For `as`, the parsed type is already the target. For `:`, nimgen reads the
anonymous `typeStruct` and emits one Nim field per `StructField`; a
self-reference is a `ptr` to the same encoded name, for example:

```nim
type zcuser = object
  next: ptr zcuser
  value: int
```

Field names use `normSym`, so `my_value` becomes `myzuvalue` both in the object
declaration and at every `nkField` access.

Type declarations are global-only, so nimgen emits each `TypeDecl` at its
statement position. A declaration that failed to parse carries `typeError` and
emits nothing; the program is rejected before code generation anyway when any
diagnostic is present.

<a id="INT-NIMGEN-DEFAULTS"></a>
### Field defaults

Nim object types cannot carry per-field defaults. Nimgen therefore records the
constant initializers from each `type X:` body in `typeDefaults`, keyed by the
source type name. When `visit(Decl)` sees an entry with no initializer, it asks
`defaultCtor` for a constructor:

```nim
var settings: zcsettings = zcsettings(retries: 3)
```

`defaultCtor` walks the nominal struct's fields. An explicit constant is
emitted with the ordinary expression visitor. A by-value field whose own
struct type has defaults is initialized recursively, so nested defaults are
preserved. Fields without a default are omitted and keep Nim's zero value.
There is no constructor when no field, directly or recursively, has a default.

<a id="INT-NIMGEN-CASTS"></a>
### Casts

`visit(Cast)` checks whether the operand's resolved type is already the target
type. If so, it emits the operand unchanged; otherwise it emits:

```nim
cast[<target type>](<value>)
```

The identity case covers aliases and repeated casts to the same type, and
avoids an unnecessary cast of closure values. A real nominal boundary, pointer
reinterpretation, or slice/function conversion uses Nim `cast`. Sema has
already rejected unsafe source-level casts with `errInvalidCast`.

## Memory

<a id="INT-NIMGEN-MEMORY"></a>
### Allocation and array literals

`alloc` emits:

```nim
cast[<ptr type>](kovyRuntime.kovyAlloca((<count>) * sizeof(<element type>)))
```

If the element type is a function type, it uses `kovyAllocaZeroed` instead so
Nim closure slots are safe to assign. `void` element allocation never reaches
this path because sema rejects it.

An array literal emits:

```nim
kovyRuntime.kovySlice(
  kovyRuntime.kovyArrayLit(<count>, <element type>[, <element>, ...]),
  <count>)
```

The macro allocates zeroed storage and assigns each element in order. It
returns a pointer to the first element; the outer `kovySlice` attaches the
length and produces the Kovy slice value. See
[INT-RUNTIME-ARRAYLIT](runtime.md#INT-RUNTIME-ARRAYLIT) and
[INT-RUNTIME-SLICES](runtime.md#INT-RUNTIME-SLICES).

`#expr` emits `(expr)[]`. `addr expr` emits `addr (expr)`. Pointer arithmetic
is emitted as ordinary `+`/`-`; `syskovy` supplies the overloads.

## Slices

<a id="INT-NIMGEN-SLICES"></a>
### Index, range, and field lowering

| Kovy | Nim |
|---|---|
| `s[i]` | `kovyRuntime.kovyIndex(s, i)[]` |
| `s[a..b]` | `kovyRuntime.kovySliceRange(s, a, b)` |
| `p[a..b]` | `kovyRuntime.kovySliceRange(p, a, b)` |
| `s.data` | `(s).data` |
| `s.len` | `(s).len` |

Indexing emits the pointer returned by `kovyIndex` and immediately dereferences
it with Nim `[]`. That dereference is an lvalue, so assignments such as
`s[1] = 2` emit `kovyIndex(s, 1)[] = 2`.

Ranges choose the slice or pointer overload by the target's Nim type. A field
emits `(target).field` with the encoded field name; for a slice this selects
the `data`/`len` members of `KovySlice[T]`, and for a struct it selects the
generated Nim object field. `data` and `len` are not assigned because sema
rejects those assignments.

## Non-concrete types

<a id="INT-NIMGEN-NONCONCRETE"></a>
### `errNonConcreteType`

`nimType` reports `errNonConcreteType` when it encounters a pointer whose
immediate pointee is `void`, or a slice whose element type is `void`. It still
returns a placeholder Nim type (`pointer` or `KovySlice[int]`) so generation
can continue.

This check is in nimgen, not sema. Programs such as `void* p` therefore pass
lexer, parser, sema, and `finalize`, and fail only when nimgen runs. A nested
void pointer (`void**`) reports one error at the inner `void*` and then emits
`ptr pointer`.

Nimgen can report the same error more than once if the same non-concrete type
is emitted in several places, for example in several declarations or function
signatures.

## Runtime name collisions

<a id="INT-NIMGEN-RESERVED"></a>
### Runtime names

The generated import excludes three helper names so a user declaration cannot
be confused with the runtime macro/template. User symbols whose encoded names
collide with runtime or module names are prefixed with `z`. Examples from
`tests/tPtr.nim`:

| Source | Generated |
|---|---|
| `kovyruntime` | `zkovyruntime` |
| `kovyalloca` | `zkovyalloca` |
| `kovyarraylit` | `zkovyarraylit` |
| `kovyslice` or `KovySlice` | `zkovyslice` |
| `kovyindex` | `zkovyindex` |
| `kovyslicerange` | `zkovyslicerange` |
| `kovyprintlnint` | `zkovyprintlnint` |
| `syskovy` | `zsyskovy` |

The comparison is case-insensitive after the first character and ignores
underscores, matching Nim identifier rules.

## Implementation

- `src/visitors/nimgen.nim`: all emission
- `src/syskovy.nim`: runtime helpers
- `src/builtins.nim`: built-in registry used for resolved names
- `tests/tFunc.nim`, `tests/tPtr.nim`: generated-source assertions
- `tests/tBuiltins.nim`: built-in lowering and first-class references
- `tests/tNimgen.nim`: type declarations, casts, field encoding, and defaults
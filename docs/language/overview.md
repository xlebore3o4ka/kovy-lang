# Language overview

<!-- doc-id: KOVY-OVERVIEW -->
<!-- status: current -->

<a id="KOVY-OVERVIEW"></a>
Kovy is a small statically typed language implemented in this repository. A
source file is one indentation-sensitive program. There are no modules,
imports, packages, or classes. `type` declarations provide nominal types,
aliases, and struct-shaped types with fields and constant field defaults.

## Current feature set

- Scalar types: `int`, `bool`, `void`.
- Mutable and immutable variable declarations.
- Function declarations, nested functions, function values, function types,
  forward declarations, and global overloads.
- Pointers, stack allocation with `alloc`, dereference `#`, address-of
  `addr`, and pointer arithmetic.
- Slices `T[]` with bounds-checked indexing, ranges, and the `data`/`len`
  fields.
- Array literals, which allocate stack storage and produce a slice.
- `if` / `elif` / `else`, `while`, `break`, `continue`, and `return`.
- Integer and boolean literals, calls, unary/binary operators, assignment.
- `type` declarations: nominal types (`type X = T`), aliases (`type X as T`),
  and struct types (`type X:`) with fields, constant field defaults, and
  recursive pointer/slice/function fields.
- Explicit `as` casts (`expr as T`) with compile-time safety checks.
- A small fixed set of built-in functions: `println` and `assert`.

There is no string type, character type, floating-point type, enum, union,
array value type, closure syntax, `for` loop, `switch`, exception, or module
system. Structs have fields but no methods or constructors; `type X:` is the
only record feature. See [SYN-TYPE-DECL](types.md#SYN-TYPE-DECL) and
[SYN-EXPR-CAST](expressions.md#SYN-EXPR-CAST). The only predefined functions are the built-ins
documented in [builtins](builtins.md#KOVY-BUILTINS); there is no general
standard library visible to Kovy source.

## Program shape

<a id="SEM-OVERVIEW-PROGRAM"></a>
A program is a global block of statements. Declarations and executable
statements may be interleaved. Function declarations become generated Nim
procedures; other top-level statements become part of a generated top-level
Nim `block`.

```kovy
int mut counter = 0

int next():
  counter = counter + 1
  return counter

int value = next()
```

## Execution model

<a id="SEM-OVERVIEW-MEMORY"></a>
The compiler emits Nim source and imports helper code from `src/syskovy.nim`.
`alloc` and array literals use `alloca`-style stack storage in the generated
program. There is no heap allocator, garbage collector, or `free` operation
in the current language.

Lifetime analysis rejects a pointer or slice that provably points into a
function's stack frame when it is returned, stored into longer-lived memory, or
passed to a callee that may keep it. It is a conservative escape analysis, not
a general borrow checker, and it does not prove every rejection necessary.

See [pointers](pointers.md#KOVY-POINTERS) and
[slices](slices.md#KOVY-SLICES) for the current memory rules.

## Compilation stages

<a id="SEM-OVERVIEW-PIPELINE"></a>
1. `src/parser/lexer.nim` turns text into tokens, indentation tokens, and
   statement separators.
2. `src/parser/parser.nim` builds the AST.
3. `src/visitors/sema.nim` resolves names, checks types and contexts, and
   annotates the AST.
4. `src/visitors/nimgen.nim` emits Nim source.
5. The generated Nim source is compiled by Nim; Kovy itself does not run a
   later type checker or linker.

The reusable pipeline is documented in [pipeline](pipeline.md#KOVY-PIPELINE).
The user-facing `kovy` executable provides `check`, which reports diagnostics;
`emit`, which writes generated Nim plus the `syskovy.nim` runtime; `build`,
which additionally runs the Nim compiler on the generated source; and `run`,
which compiles and executes the result. See
[REF-CLI](../reference/cli.md#REF-CLI).

## Reading this reference

- Syntax IDs begin with `SYN-`.
- Semantic rules begin with `SEM-`.
- Errors use `ERR-<ErrorKind>`.
- A concrete reproduction is `TRG-*`.
- [Grammar](grammar.md#KOVY-GRAMMAR) is the canonical syntax summary.

## Related pages

- [Lexical structure](lexical.md#KOVY-LEXICAL)
- [Indentation](indentation.md#KOVY-INDENTATION)
- [Built-in functions](builtins.md#KOVY-BUILTINS)
- [Types](types.md#KOVY-TYPES)
- [Error catalogue](../errors/index.md#KOVY-ERRORS-INDEX)
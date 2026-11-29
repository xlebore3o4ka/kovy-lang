# Built-in functions

<!-- doc-id: KOVY-BUILTINS -->
<!-- status: current -->

<a id="KOVY-BUILTINS"></a>
Kovy provides a small fixed set of functions without a declaration. They are
present in the global semantic environment before any source declaration is
visited, and code generation lowers each resolved built-in to a procedure in
`src/syskovy.nim`.

The single source of truth is the `builtins` table in `src/builtins.nim`. Adding
a built-in requires one registry entry, a procedure in `src/syskovy.nim`, and a
row on this page; `scripts/check_docs.nim` rejects a registry entry that is not
described here.

<a id="SEM-BUILTINS-REGISTRY"></a>
## Registry

The registered names are `println` and `assert`; each overload has its own
runtime procedure.

| Kovy signature | Runtime procedure | Behavior |
|---|---|---|
| `void println(int value)` | `kovyPrintlnInt` | Writes the decimal value and a newline to standard output. |
| `void println(bool value)` | `kovyPrintlnBool` | Writes `true` or `false` and a newline to standard output. |
| `void assert(bool cond)` | `kovyAssert` | Does nothing when `cond` is true. Otherwise writes `assertion failed` to standard error and exits with code `1`. |

<!-- expect-errors: OK -->
```kovy
println(1)
println(false)
assert(1 < 2)
```

<a id="SEM-BUILTINS-ENV"></a>
## Names and overloading

Built-ins are ordinary global overloads of their names.

- A global variable with a built-in name is rejected with
  `ERR-errFuncRedefinition`; the name is already a function.
- A user function may add another overload with a different signature.
- A local variable or parameter may shadow a built-in name.
- Built-ins do not consume the overload ids used to mangle user functions.

<!-- expect-errors: OK -->
```kovy
int println(int a, int b):
  return a + b

println(1, 2)
println(3)
```

The first call selects the user overload. The second call selects
`println(int)` from the registry.

<a id="SEM-BUILTINS-VALUES"></a>
## First-class values

A built-in name may be used where an expected function type selects exactly one
overload. The generated value is a direct reference to the runtime procedure,
so it can be stored in a variable, passed, or returned like any other function
value.

<!-- expect-errors: OK -->
```kovy
void(int) printInt = println
printInt(42)
```

<a id="SEM-BUILTINS-LIFETIME"></a>
## Lifetime behavior

Built-ins never return a reference and never store a reference argument, so
they are neutral for the lifetime analysis. Passing a pointer to a built-in
does not by itself trigger an escape diagnostic, and a first-class built-in
value has no captured environment.

## Related pages

- [Functions](functions.md#KOVY-FUNCTIONS)
- [Overloads](overloads.md#KOVY-OVERLOADS)
- [Runtime helpers](../internals/runtime.md#INT-RUNTIME-BUILTINS)
- [Nim generation](../internals/nimgen.md#INT-NIMGEN-CALLS)
- [Semantic analysis](../internals/sema.md#INT-SEMA-FUNCTIONS)
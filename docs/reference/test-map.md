# Test map

<!-- doc-id: REF-TEST-MAP -->
<!-- status: current -->

<a id="REF-TEST-MAP"></a>
Every test in `tests/` is listed here with the documentation it exercises.
Tests are the regression contract for the documented behavior. A test marked
with an error kind asserts that the kind is present; the error page's `TRG-*`
sections provide the complete, ordered reproducer.

Run the suite with:

```text
nimble test --hints:off --warnings:off
```

<a id="REF-TEST-MAP-FUNC"></a>
## `tests/tFunc.nim`

| Test | Covers |
|---|---|
| grouped parameters become separate arguments | `SYN-FUNC-PARAMS`, `SEM-FUNC-PARAMS` |
| parameter groups can change type | `SYN-FUNC-PARAMS`, `SEM-FUNC-PARAMS` |
| grouped mutable parameters share mutability | `SYN-FUNC-PARAMS`, `SYN-MUT` |
| void calls are not discarded | `SEM-FUNC-RETURN`, `INT-NIMGEN-CALLS` |
| overloaded void calls are not discarded | `SEM-OVL-RESOLUTION`, `INT-NIMGEN-CALLS` |
| forward declaration and definition match | `SEM-FUNC-FORWARD` |
| unresolved forward declaration is reported | `ERR-errUnresolvedForward` (`TRG-errUnresolvedForward-never-defined`) |
| recursive calls are resolved | `SEM-FUNC-ORDER`, `SEM-FUNC-VALUES` |
| default parameter values are forbidden | `ERR-errDefaultForbidden` (`TRG-errDefaultForbidden-single`) |
| all paths returning through if/else are accepted | `SEM-FLOW-RETURN-PATHS` |
| missing return path is reported | `ERR-errNotAllPathsReturn` (`TRG-errNotAllPathsReturn-missing-else`) |
| while true does not require a return after the loop | `SEM-FLOW-EXITS-LOOP`, `SEM-FLOW-RETURN-PATHS` |
| while true with break still requires a return | `ERR-errNotAllPathsReturn` (`TRG-errNotAllPathsReturn-while-break`) |
| break in a nested loop does not exit the outer loop | `SEM-FLOW-EXITS-LOOP` |
| code after an exhaustive if/else is unreachable | `ERR-errUnreachableCode` (`TRG-errUnreachableCode-after-exhaustive-if`) |
| empty function body is rejected | `ERR-errEmptyFunctionBody` |
| nested functions cannot be overloaded | `ERR-errFuncRedefinition` (`TRG-errFuncRedefinition-nested-overload`) |
| function values can be declared and called | `SEM-FUNC-VALUES`, `SYN-TYPE-SYNTAX` |
| functions can be passed as arguments | `SEM-FUNC-VALUES`, `SEM-FUNC-PARAMS` |
| functions can be returned and called | `SEM-FUNC-VALUES`, `SYN-EXPR-CALL` |
| mutable parameters are preserved in function types | `SEM-FUNC-VALUES`, `SYN-TYPE-SYNTAX` |
| overloaded functions resolve by expected type | `SEM-OVL-REFERENCES` |
| overloaded functions resolve as call arguments | `SEM-OVL-REFERENCES`, `SEM-OVL-RESOLUTION` |
| ambiguous function references are rejected | `ERR-errAmbiguousFunctionReference` (`TRG-errAmbiguousFunctionReference-initializer`) |
| mutable function variables can be reassigned | `SEM-MUT-ASSIGN`, `SEM-FUNC-VALUES` |
| void functions can be stored in function values | `SEM-FUNC-VALUES` |
| function values can return void functions | `SEM-FUNC-VALUES`, `SYN-EXPR-CALL` |

<a id="REF-TEST-MAP-BUILTINS"></a>
## `tests/tBuiltins.nim`

| Test | Covers |
|---|---|
| defines the expected functions | `SEM-BUILTINS-REGISTRY`, `INT-RUNTIME-BUILTINS` |
| runtime names are recognisable | `INT-NIMGEN-NAMES` |
| out-of-range ids are rejected | `SEM-BUILTINS-REGISTRY` |
| println resolves by argument type | `SEM-BUILTINS-REGISTRY`, `INT-NIMGEN-CALLS` |
| a bool expression selects the bool overload | `SEM-OVL-RESOLUTION`, `SEM-BUILTINS-REGISTRY` |
| assert lowers to the runtime | `SEM-BUILTINS-REGISTRY`, `INT-NIMGEN-CALLS` |
| no matching builtin reports existing overload diagnostics | `ERR-errNoMatchingOverload`, `INT-SEMA-CALLS` |
| too many arguments report the overload set | `ERR-errNoMatchingOverload`, `INT-SEMA-CALLS` |
| a wrong assert argument is an argument mismatch | `ERR-errArgMismatch` |
| wrong arity for assert uses the callable path | `ERR-errWrongArity` |
| builtin names cannot be global variables | `SEM-BUILTINS-ENV`, `ERR-errFuncRedefinition` |
| user overloads with another signature are allowed | `SEM-BUILTINS-ENV`, `SEM-OVL-SIGNATURE` |
| local variables may shadow a builtin | `SEM-BUILTINS-ENV` |
| builtins do not consume user overload ids | `SEM-BUILTINS-ENV`, `INT-NIMGEN-NAMES` |
| a user name matching a runtime name is escaped | `INT-NIMGEN-NAMES` |
| a builtin can be stored in a function value | `SEM-BUILTINS-VALUES`, `INT-NIMGEN-CALLS` |
| the right overload is selected by the expected type | `SEM-BUILTINS-VALUES`, `SEM-OVL-REFERENCES` |
| first-class builtins are lifetime-neutral | `SEM-BUILTINS-LIFETIME` |
| println and assert run | `SEM-BUILTINS-REGISTRY`, `INT-RUNTIME-BUILTINS` |
| assert(false) writes to stderr and exits with 1 | `SEM-BUILTINS-REGISTRY`, `INT-RUNTIME-BUILTINS` |

<a id="REF-TEST-MAP-LIFETIME"></a>
## `tests/tLifetime.nim`

| Test | Covers |
|---|---|
| empty value is empty and known | internal `Value` model |
| cell values and union accumulate cells | internal `Value` model |
| union is commutative for contents | internal `Value` model |
| unknown and function-unknown values are preserved | `ERR-errUnknownLifetime` model |
| cell owners and caller owners | ownership model |
| frame, caller and global predicates | ownership model |
| unknown cells are treated as dead frames | ownership model |
| function parameters are replaced by arguments | `ERR-errArgLifetimeEscape` substitution |
| caller contents are replaced by actual contents | `ERR-errArgLifetimeEscape` substitution |
| a missing argument becomes unknown | `ERR-errUnknownLifetime` substitution |
| new environments can be nested | internal environment model |
| merging branches unions cell contents | branch fixpoint |
| pointer and function types are references | `SEM-PTR-LIFETIME` |
| returning stack allocation is rejected | `ERR-errReturnLocalPointer` (`TRG-errReturnLocalPointer-alloc`) |
| returning a local allocation is rejected | `ERR-errReturnLocalPointer` (`TRG-errReturnLocalPointer-local`) |
| returning an array literal is rejected | `ERR-errReturnLocalPointer` (`TRG-errReturnLocalPointer-array`) |
| returning the address of a local is rejected | `ERR-errReturnLocalPointer` (`TRG-errReturnLocalPointer-address`) |
| returning the address of a global is accepted | `SEM-PTR-LIFETIME` near miss |
| returning a caller pointer is accepted | `SEM-PTR-LIFETIME` near miss |
| storing the address of a local into a global is rejected | `ERR-errStoreLocalPointer` (`TRG-errStoreLocalPointer-global-address`) |
| storing a local function pointer allocation into a global is rejected | `ERR-errStoreLocalPointer` (`TRG-errStoreLocalPointer-global-function`) |
| a callee that stores its argument into a global rejects a local argument | `ERR-errArgLifetimeEscape` (`TRG-errArgLifetimeEscape-global-store`) |
| a callee that only writes through its argument accepts a local argument | `SEM-PTR-LIFETIME` near miss |
| a nested function cannot return a captured local address | `ERR-errReturnLocalPointer` (`TRG-errReturnLocalPointer-closure`) |
| a nested function can return a captured value | `SEM-PTR-LIFETIME` near miss |
| a dispatcher that calls an escaping function rejects a local argument | `ERR-errArgLifetimeEscape` (`TRG-errArgLifetimeEscape-dispatcher`) |
| an unknown dispatcher rejects a local argument | `ERR-errArgLifetimeEscape` (`TRG-errArgLifetimeEscape-unknown-dispatcher`) |
| returning the contents of an uninitialized pointer is rejected | `ERR-errUnknownLifetime` (`TRG-errUnknownLifetime-return`) |
| reading an int through pointer arithmetic is not a lifetime error | `SEM-PTR-LIFETIME` near miss |
| storing an unknown scalar into a global is rejected | `ERR-errUnknownLifetime` |
| reading an unknown scalar into a local is accepted | `SEM-PTR-LIFETIME` near miss |
| pointer difference cannot launder a local address | `ERR-errReturnLocalPointer` (`TRG-errReturnLocalPointer-launder`) |
| a helper returning a frame-derived offset cannot launder it | `ERR-errReturnLocalPointer` (`TRG-errReturnLocalPointer-launder-helper`) |
| stashing a frame-derived offset in a global is rejected | `ERR-errStoreLocalPointer` (`TRG-errStoreLocalPointer-offset`) |
| pointer difference of caller pointers is accepted | `SEM-PTR-LIFETIME` near miss |
| a cast preserves the provenance of a local slice | `SEM-TYPE-CASTS`, `SEM-PTR-LIFETIME` |
| returning a local nominal slice is rejected | `ERR-errReturnLocalPointer`, `SEM-TYPE-CASTS` |
| a struct with only scalar fields is not a reference | `SEM-TYPE-FIELDS`, `SEM-PTR-LIFETIME` |
| returning a slice stored in a local struct is rejected | `ERR-errReturnLocalPointer`, `SEM-TYPE-FIELDS` |
| storing a local slice into a global struct field is rejected | `ERR-errStoreLocalPointer`, `SEM-TYPE-FIELDS` |
| a pointer field from a caller is accepted | `SEM-TYPE-FIELDS`, `SEM-PTR-LIFETIME` near miss |
| a self-pointer parameter can be stored and returned | `SEM-TYPE-RECURSIVE`, `SEM-PTR-LIFETIME` |
| an allocated self-pointer cannot escape | `ERR-errReturnLocalPointer`, `SEM-TYPE-RECURSIVE` |

<a id="REF-TEST-MAP-PTR"></a>
## `tests/tPtr.nim`

| Test | Covers |
|---|---|
| pointer syntax | `SYN-PTR-TYPE`, `SEM-TYPE-PTR` |
| pointer suffixes repeat | `SYN-PTR-TYPE`, `SEM-TYPE-PTR` |
| pointer to function type | `SYN-TYPE-SYNTAX`, `SEM-PTR-FUNCTION` |
| sameType compares pointers | `SEM-TYPE-SAME` |
| hash is stable for pointers | `SEM-TYPE-SAME` (internal hash contract) |
| allocates a pointer to the element type | `SYN-ALLOC`, `SEM-PTR-ALLOC-MEMORY`, `INT-RUNTIME-ALLOCA` |
| count expression keeps its precedence | `SYN-ALLOC`, `REF-PRECEDENCE` |
| count multiplication keeps its precedence | `SYN-ALLOC`, `REF-PRECEDENCE` |
| pointer element type | `SYN-ALLOC`, `SEM-PTR-ALLOC-MEMORY` |
| non-number count is rejected | `ERR-errAllocCount` (`TRG-errAllocCount-bool`) |
| alloc of void is rejected | `ERR-errAllocVoid` (`TRG-errAllocVoid-alloc`) |
| alloc inside a loop is rejected | `ERR-errAllocInLoop` (`TRG-errAllocInLoop-alloc`) |
| alloc inside a branch in a loop is rejected | `ERR-errAllocInLoop` (`TRG-errAllocInLoop-branch`) |
| alloc outside a loop is allowed | `SEM-PTR-ALLOC-MEMORY` |
| alloc inside a function declared in a loop is allowed | `ERR-errAllocInLoop` (`TRG-errAllocInLoop-nested-function-allowed`) |
| allocates and fills an int slice | `SEM-ARR-MEMORY`, `INT-RUNTIME-ARRAYLIT`, `INT-RUNTIME-SLICES` |
| slice data can be used as a pointer | `SEM-SLICE-FIELDS`, `SEM-PTR-SLICES` |
| mutable pointer variable | `SYN-PTR-DEREF`, `SEM-MUT-PTR` |
| pointer arithmetic operand | `SEM-PTR-ARITHMETIC`, `SYN-PTR-DEREF` |
| double dereference | `SYN-PTR-DEREF`, `SEM-PTR-RULES` |
| dereferencing a non-pointer is rejected | `ERR-errDerefNonPointer` (`TRG-errDerefNonPointer-mutable-scalar`) |
| immutable pointer variable cannot write | `ERR-errImmutableAssignment`, `SEM-MUT-WRITE` |
| immutable pointer variable can read | `SEM-MUT-WRITE` |
| pointer arithmetic keeps write permission from a mutable pointer | `SEM-PTR-ARITHMETIC`, `SEM-MUT-WRITE` |
| pointer arithmetic from an immutable pointer cannot write | `ERR-errImmutableAssignment`, `SEM-PTR-ARITHMETIC` |
| pointer difference is not writable | `ERR-errDerefNonPointer`, `SEM-PTR-ARITHMETIC` |
| addr as a binary operand is parenthesized | `SYN-PTR-ADDR`, `INT-NIMGEN-NAMES` |
| addr becomes writable only through a mutable symbol | `SYN-PTR-ADDR`, `SEM-MUT-PTR` |
| immutable symbol holding an address cannot write | `ERR-errImmutableAssignment`, `SEM-PTR-DEREF-GRANT` |
| direct addr dereference cannot write | `ERR-errImmutableAssignment`, `SEM-PTR-DEREF-GRANT` |
| direct alloc dereference cannot write | `ERR-errImmutableAssignment`, `SEM-PTR-DEREF-GRANT` |
| mutable pointer parameter can write | `SEM-FUNC-PARAMS`, `SEM-MUT-WRITE` |
| immutable pointer parameter cannot write | `ERR-errImmutableAssignment`, `SEM-FUNC-PARAMS` |
| mutable pointer return grants write access | `SEM-MUT-RETURN`, `SEM-PTR-DEREF-GRANT` |
| immutable pointer return does not grant write access | `ERR-errImmutableAssignment`, `SEM-MUT-RETURN` |
| addr of a dereference requires a mutable pointer | `ERR-errAddrFromImmutable` (`TRG-errAddrFromImmutable-immutable-deref`) |
| mutable symbol | `SYN-PTR-ADDR` |
| dereference | `SYN-PTR-ADDR`, `SEM-MUT-PTR` |
| mutable function call | `SYN-PTR-ADDR`, `SEM-MUT-RETURN` |
| mutable pointer variable yields pointer to pointer | `SYN-PTR-ADDR`, `SYN-PTR-TYPE` |
| immutable expression is rejected | `ERR-errAddrFromImmutable` (`TRG-errAddrFromImmutable-immutable-variable`) |
| valid operations | `SEM-PTR-ARITHMETIC` |
| int - ptr is rejected | `ERR-errBinaryMismatch`, `SEM-PTR-ARITHMETIC` |
| ptr + ptr is rejected | `ERR-errBinaryMismatch`, `SEM-PTR-ARITHMETIC` |
| ptr - ptr with different pointee types is rejected | `ERR-errBinaryMismatch`, `SEM-PTR-ARITHMETIC` |
| pointer comparison is rejected | `ERR-errBinaryMismatch`, `SEM-PTR-ARITHMETIC` |
| call through a function pointer | `SEM-PTR-FUNCTION`, `SYN-EXPR-CALL`, `SYN-PTR-DEREF` |
| call through pointer arithmetic | `SEM-PTR-FUNCTION`, `SEM-PTR-ARITHMETIC` |
| unparenthesized call is parsed inside the dereference | `SYN-EXPR-UNARY`, `ERR-errNotCallable` |
| user symbols colliding with syskovy names are escaped | `INT-NIMGEN-NAMES` |

<a id="REF-TEST-MAP-SEMA"></a>
## `tests/tSema.nim`

| Test | Covers |
|---|---|
| formatted locations put line before column | `SEM-PIPELINE-DIAGNOSTICS`, `INT-ERROR-FORMATTING` |
| infers the element type from the first element | `SEM-ARR-INFERENCE` |
| infers bool elements | `SEM-ARR-INFERENCE` |
| uses the explicit element type | `SEM-ARR-INFERENCE`, `SYN-ARRAY-LITERAL` |
| empty literal with an explicit element type | `SEM-ARR-INFERENCE`, `INT-RUNTIME-ARRAYLIT` |
| empty literal without an element type is rejected | `ERR-errArrayTypeRequired` (`TRG-errArrayTypeRequired-declaration`) |
| mismatched elements are rejected | `ERR-errDoesNotFit`, `SEM-ARR-INFERENCE` |
| mismatched elements are rejected with an explicit type | `ERR-errDoesNotFit`, `SEM-ARR-INFERENCE` |
| void element type is rejected | `ERR-errAllocVoid` (`TRG-errAllocVoid-array-explicit`) |
| void inferred from the first element is rejected | `ERR-errAllocVoid` (`TRG-errAllocVoid-array-inferred`) |
| mutable elements are read as values | `SEM-ARR-INFERENCE` |
| literal inside a loop is rejected | `ERR-errAllocInLoop` (`TRG-errAllocInLoop-array-literal`) |
| literal inside a function declared in a loop is allowed | `ERR-errAllocInLoop` (`TRG-errAllocInLoop-nested-function-allowed`) |
| break inside a function declared in a loop is rejected | `ERR-errContextScope` |
| suggests a close name from the current scope | `ERR-errUnknownSymbol`, `SEM-SCOPE-VISIBILITY` |
| suggests names from outer scopes | `ERR-errUnknownSymbol`, `SEM-SCOPE-VISIBILITY` |
| prefers the closest visible name | `ERR-errUnknownSymbol`, `SEM-SCOPE-VISIBILITY` |
| suggests function names | `ERR-errUnknownSymbol`, `SEM-SCOPE-FUNCTIONS` |
| does not suggest a distant name | `ERR-errUnknownSymbol` |
| a nominal type is distinct from its underlying type | `SEM-TYPE-DECL`, `SEM-TYPE-FITS` |
| an explicit cast converts to and from a nominal type | `SEM-TYPE-CASTS`, `ERR-errInvalidCast` |
| a nested nominal type needs one cast per boundary | `SEM-TYPE-CASTS` |
| an alias is the target type | `SEM-TYPE-DECL`, `SEM-TYPE-FITS` |
| a nominal slice does not inherit slice members | `SEM-TYPE-DECL`, `ERR-errUnknownField` |
| a nominal slice needs an explicit cast before indexing | `SEM-TYPE-CASTS` |
| a type and a value cannot share a scope | `ERR-errRedeclaration` (`TRG-errRedeclaration-type-after-value`) |
| a type and a function cannot share a scope | `ERR-errRedeclaration` (`TRG-errRedeclaration-function-after-type`) |
| a nested scope may shadow a type name | `ERR-errRedeclaration` near miss |
| a type declaration is rejected outside global scope | `ERR-errTypeOutsideGlobal` (`TRG-errTypeOutsideGlobal-function-body`) |
| fields are read through a nominal struct | `SEM-TYPE-FIELDS` |
| fields may be replaced through a mutable struct variable | `SEM-TYPE-FIELDS`, `SEM-MUT-WRITE` |
| fields are read-only through an immutable struct variable | `SEM-TYPE-FIELDS`, `ERR-errImmutableAssignment` |
| unknown fields are rejected | `ERR-errUnknownField` (`TRG-errUnknownField-struct`) |
| a nominal struct does not inherit fields | `SEM-TYPE-DECL`, `ERR-errUnknownField` |
| an alias exposes the target struct's fields | `SEM-TYPE-FIELDS` |
| duplicate fields are rejected | `ERR-errRedeclaration` |
| mut on a field is rejected | `ERR-errIllformedField` |
| functions and nested types are rejected in a struct body | `ERR-errIllformedField` |
| slice fields can be replaced but not written through | `SEM-TYPE-FIELDS`, `ERR-errImmutableAssignment` |
| a constant initializer is accepted | `SEM-TYPE-FIELDS`, `SEM-TYPE-FIELD-DEFAULTS` |
| a non-constant initializer is rejected | `ERR-errNotCompileTimeValue` |
| an initializer must fit the field type | `ERR-errDoesNotFit` |
| an initializer is type-checked as an expression | `SEM-TYPE-FIELDS` |
| pointers may be cast to other pointer types | `SEM-TYPE-CASTS` |
| slices may be cast when the element type matches | `SEM-TYPE-CASTS` |
| an unsafe primitive cast is rejected | `ERR-errInvalidCast` |
| slices with different element types cannot be cast | `ERR-errInvalidCast` |
| a nominal pointer does not inherit dereference | `SEM-TYPE-DECL`, `SEM-TYPE-CASTS` |
| an alias pointer keeps dereference | `SEM-TYPE-DECL` |
| a void field is rejected | `ERR-errNonConcreteType` |
| a self-reference through a pointer is accepted | `SEM-TYPE-RECURSIVE` |
| a pointer self-reference is reachable through a dereference | `SEM-TYPE-RECURSIVE`, `SEM-TYPE-FIELDS` |
| a self-reference through a slice is accepted | `SEM-TYPE-RECURSIVE` |
| a by-value self-reference is rejected | `ERR-errRecursiveType` (`TRG-errRecursiveType-direct`) |
| a failed declaration does not reserve its name | `ERR-errTypeSyntax` |
| a recursive pointer type starts a parameter group | `SEM-FUNC-PARAMS`, `SEM-TYPE-RECURSIVE` |

<a id="REF-TEST-MAP-SLICES"></a>
## `tests/tSlice.nim`

| Test | Covers |
|---|---|
| slice syntax | `SYN-TYPE-SLICE`, `SEM-TYPE-SLICE` |
| nested slice syntax | `SYN-TYPE-SLICE`, `SEM-TYPE-SLICE` |
| pointer to slice syntax | `SYN-TYPE-SLICE`, `SYN-PTR-TYPE` |
| sameType compares slices exactly | `SEM-TYPE-SAME`, `SEM-TYPE-SLICE` |
| hash is stable for slices | `SEM-TYPE-SAME` (internal hash contract) |
| a literal has slice type | `SEM-ARR-INFERENCE`, `SEM-TYPE-SLICE` |
| a literal is lowered to a slice | `INT-NIMGEN-SLICES`, `INT-RUNTIME-SLICES` |
| a slice does not decay to a pointer | `ERR-errDoesNotFit`, `SEM-PTR-SLICES` |
| a pointer is not a slice | `ERR-errDoesNotFit`, `SEM-PTR-SLICES` |
| a slice can be converted with data | `SEM-SLICE-FIELDS`, `SEM-PTR-SLICES` |
| a pointer can be sliced | `SYN-SLICE-RANGE`, `SEM-PTR-SLICES` |
| indexing a slice returns the element | `SYN-SLICE-INDEX`, `INT-NIMGEN-SLICES` |
| indexing a mutable slice can write | `SEM-MUT-WRITE`, `INT-NIMGEN-SLICES` |
| indexing an immutable slice cannot write | `ERR-errImmutableAssignment`, `SEM-MUT-WRITE` |
| indexing a pointer is rejected | `ERR-errSubscriptTarget` (`TRG-errSubscriptTarget-pointer-index`) |
| pointer indexing is rejected even with a write | `ERR-errSubscriptTarget` |
| a non-int index is rejected | `ERR-errSubscriptType` (`TRG-errSubscriptType-bool-index`) |
| indexing a non-slice is rejected | `ERR-errSubscriptTarget` (`TRG-errSubscriptTarget-scalar-index`) |
| len is an int | `SEM-SLICE-FIELDS` |
| data is a pointer | `SEM-SLICE-FIELDS` |
| a writable slice permits writing through data | `SEM-SLICE-FIELDS`, `SEM-MUT-WRITE` |
| an immutable slice does not permit writing through data | `ERR-errImmutableAssignment` |
| data is not assignable | `ERR-errImmutableAssignment` |
| len is not assignable | `ERR-errImmutableAssignment` |
| unknown fields are rejected | `ERR-errUnknownField` (`TRG-errUnknownField-slice-unknown`) |
| fields on pointers are rejected | `ERR-errUnknownField` (`TRG-errUnknownField-pointer`) |
| slicing a slice returns a slice | `SYN-SLICE-RANGE`, `SEM-SLICE-BOUNDS` |
| slicing a pointer returns a slice | `SYN-SLICE-RANGE`, `SEM-PTR-SLICES` |
| range bounds must be ints | `ERR-errSubscriptType` |
| slicing a non-slice is rejected | `ERR-errSubscriptTarget` (`TRG-errSubscriptTarget-scalar-range`) |
| a whole sub-slice is not assignable | `ERR-errSliceAssignment` |
| a whole pointer range is not assignable | `ERR-errSliceAssignment` |
| a mutable slice variable can be rebound | `SEM-MUT-WRITE` |
| an immutable slice variable cannot be rebound | `ERR-errImmutableAssignment` |
| an element of a sub-slice is writable | `SEM-MUT-WRITE`, `INT-NIMGEN-SLICES` |
| an element of an immutable sub-slice is not writable | `ERR-errImmutableAssignment` |
| addr of a mutable slice yields a pointer to a slice | `SYN-PTR-ADDR`, `SEM-TYPE-SLICE` |
| addr of an immutable slice is rejected | `ERR-errAddrFromImmutable` |
| returning a local slice is rejected | `ERR-errReturnLocalPointer`, `SEM-PTR-LIFETIME` |
| returning a local array literal is rejected | `ERR-errReturnLocalPointer` |
| returning data of a local slice is rejected | `ERR-errReturnLocalPointer` |
| storing a local slice into a global is rejected | `ERR-errStoreLocalPointer` |
| storing data of a local slice into a global is rejected | `ERR-errStoreLocalPointer` |
| returning a slice parameter is accepted | `SEM-PTR-LIFETIME` near miss |
| returning a sub-slice of a parameter is accepted | `SEM-PTR-LIFETIME` near miss |
| indexing, lengths, and sub-slice writes run | `SEM-SLICE-BOUNDS`, `INT-RUNTIME-SLICES` |
| writing through data runs | `SEM-SLICE-FIELDS`, `INT-RUNTIME-SLICES` |
| pointer ranges run | `SYN-SLICE-RANGE`, `INT-RUNTIME-SLICES` |
| nested slices run | `SEM-ARR-NESTED`, `INT-RUNTIME-SLICES` |
| empty ranges are allowed | `SEM-SLICE-BOUNDS` |
| out-of-bounds indexing raises IndexDefect | `SEM-SLICE-BOUNDS` |
| a negative index raises IndexDefect | `SEM-SLICE-BOUNDS` |
| an out-of-bounds slice range raises RangeDefect | `SEM-SLICE-BOUNDS` |
| a reversed slice range raises RangeDefect | `SEM-SLICE-BOUNDS` |
| a negative pointer range raises RangeDefect | `SEM-SLICE-BOUNDS` |

<a id="REF-TEST-MAP-TYPES"></a>
## `tests/tTypes.nim`

| Test | Covers |
|---|---|
| primitive type names | `SEM-TYPE-INT`, `SEM-TYPE-BOOL`, `SEM-TYPE-VOID`, `SEM-TYPE-STRINGS` |
| mutable types wrap their argument | `SEM-MUT-TYPE`, `SEM-TYPE-SAME` |
| function types keep return and argument types | `SEM-TYPE-FUNC`, `SYN-TYPE-SYNTAX` |
| sameType compares primitives | `SEM-TYPE-SAME` |
| sameType compares mutable wrappers | `SEM-TYPE-SAME` |
| sameType compares function signatures | `SEM-TYPE-SAME` |
| hash is stable for equal types | `SEM-TYPE-SAME` (internal hash contract) |
| function type without parameters | `SYN-TYPE-SYNTAX`, `SEM-TYPE-FUNC` |
| function type with mutable and immutable parameters | `SYN-TYPE-SYNTAX`, `SYN-MUT` |
| nested function types | `SYN-TYPE-SYNTAX`, `SEM-TYPE-FUNC` |
| a placeholder equals its full declaration | `SEM-TYPE-USER`, `SEM-TYPE-RECURSIVE` |
| different nominal names stay distinct | `SEM-TYPE-USER`, `SEM-TYPE-SAME` |

<a id="REF-TEST-MAP-NIMGEN"></a>
## `tests/tNimgen.nim`

| Test | Covers |
|---|---|
| a nominal struct becomes a Nim object | `INT-NIMGEN-TYPEDECL` |
| a nominal scalar becomes an alias | `INT-NIMGEN-TYPEDECL`, `INT-NIMGEN-CASTS` |
| an as alias becomes an alias of the target | `INT-NIMGEN-TYPEDECL` |
| a recursive pointer field becomes ptr Self | `INT-NIMGEN-TYPEDECL` |
| field names are encoded consistently | `INT-NIMGEN-TYPEDECL`, `INT-NIMGEN-NAMES` |
| a nominal boundary emits cast | `INT-NIMGEN-CASTS` |
| a cast back to the underlying type emits cast | `INT-NIMGEN-CASTS` |
| an alias cast is an identity | `INT-NIMGEN-CASTS` |
| a cast to the same nominal type is an identity | `INT-NIMGEN-CASTS` |
| a pointer cast emits the target pointer type | `INT-NIMGEN-CASTS` |
| constant defaults initialize an uninitialized struct | `INT-NIMGEN-DEFAULTS` |
| a source initializer is not replaced by defaults | `INT-NIMGEN-DEFAULTS` |
| nested struct defaults are applied recursively | `INT-NIMGEN-DEFAULTS` |
| a struct without defaults stays zero-initialized | `INT-NIMGEN-DEFAULTS` |
| defaults may contain casts | `INT-NIMGEN-DEFAULTS`, `INT-NIMGEN-CASTS` |

<a id="REF-TEST-MAP-COVERAGE"></a>
## What the tests do not cover

The test suite focuses on successful generation and a representative error per
area. The following are documented and verified through the error pages and
the docs checker rather than through a unit test:

- lexer and parser diagnostics other than `errEmptyFunctionBody`
- overload ambiguity and no-match ordering
- forward/signature/redefinition combinations
- `void*` reaching `ERR-errNonConcreteType`
- unreachable-code ranges in nested blocks
- every `TRG-*` variant on every error page

See the [error index](error-index.md#REF-ERROR-INDEX) and
[verification protocol](../_meta/verification.md#KOVY-VERIFICATION).

## Related

- [Coverage matrix](../_meta/coverage.md#KOVY-COVERAGE)
- [Error index](error-index.md#REF-ERROR-INDEX)
- [Syntax index](syntax-index.md#REF-SYNTAX-INDEX)
- [Semantics index](semantics-index.md#REF-SEMANTICS-INDEX)
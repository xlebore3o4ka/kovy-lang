# Semantic analysis internals

<!-- doc-id: INT-SEMA -->
<!-- status: current -->

<a id="INT-SEMA"></a>
`src/visitors/sema.nim` resolves names, checks types and contexts, assigns
overloads, and annotates the AST. It adds diagnostics to the shared context and
never raises for ordinary source errors.

## State

<a id="INT-SEMA-STATE"></a>
### State

| Field | Purpose |
|---|---|
| `errors` | shared `ErrorContext` |
| `files` | file tracker used in overload and lifetime messages |
| `currentScope` | current lexical scope |
| `symbolScopeStack` | per-name stack of scopes containing that name |
| `contextScopeStack` | branch/loop/function contexts |
| `overloadTable` | global overloads by name, seeded with built-ins |
| `forwardOrder` | forwards in declaration order for `finalize` |
| `nextOverloadId` | generated global function id counter, starts at 1 |
| `nominalTypes` | completed declaration for each nominal or struct type name |
| `currentScope.typeTable` | type names declared in the current lexical scope |

A `Sym` stores its token, `symbolType`, `scopeDepth`, and `builtinId`. An
`Overload` stores its signature, declaration, definition state, `overloadId`,
and `builtinId`. A `Scope` stores a depth, a symbol table, a type table, and
either a parent or the global flag. The type table lets declarations and
functions reject a value/type collision in the same scope; the parser still
owns the file-scoped uniqueness of type names.

`newSema` calls `registerBuiltins`, which turns each entry of the registry in
`src/builtins.nim` into a synthetic bodyless `FuncDecl`, a global `Overload`,
and, for the first overload of a name, a global `Sym`. Built-in overloads have
`overloadId = 0` and do not increment `nextOverloadId`, so user function
mangling is unchanged.

## Scope operations

<a id="INT-SEMA-SCOPES"></a>
### Scope operations

- `newSymbol` writes the current scope's table and pushes the scope onto
  `symbolScopeStack[name]`.
- `pushScope` creates a non-global child with depth `parent.depth + 1`, pushes
  it onto the context stack.
- `popScope` pops one entry from `symbolScopeStack` for every name in the
  scope, restores the parent, and pops the context.
- `symbolExists` is true when the per-name stack is non-empty.
- `getSymbol` reads the innermost scope in that stack.
- `symbolExistsInScope` checks only `currentScope.symbolTable`.

A name may therefore have several live scopes. Lookup always uses the last
entry of `symbolScopeStack[name]`.

## Declaration visiting

<a id="INT-SEMA-DECL"></a>
### Declarations

`visit(Decl)`:

1. Computes `symbolType` as `mut T` for a mutable declaration, otherwise `T`.
2. Iterates `declEntries` in source order.
3. Visits each initializer with the declared type as expected type.
4. Checks `fits(actual, declared)`.
5. Checks the name against the current scope only, including its `typeTable`.
6. Inserts the symbol even after an initializer or duplicate error.
7. Returns whether all entries succeeded.

Defaults in parameter declarations use the same `Decl` path.

Duplicate checks use the earlier symbol's token for the "last declared"
addinfo. The new symbol replaces the old table entry in a duplicate situation,
but the scope stack still receives another push for the name; pop removes only
the new one, leaving the old entry.

<a id="INT-SEMA-TYPEDECL"></a>
### Type declarations

`visit(TypeDecl)`:

1. Returns true immediately for an error-typed declaration; the parser has
   already reported the cause.
2. Rejects a declaration outside global scope with `errTypeOutsideGlobal` and
   returns false immediately. No name or type is registered.
3. Checks the name against `currentScope.symbolTable`. A value or function with
   the same spelling is `errRedeclaration` (or `errFuncRedefinition` for a
   built-in collision).
4. Adds the name to `currentScope.typeTable` if this scope does not have it.
5. Stores the completed `typeUser` in `nominalTypes` for `=` and `:` forms. An
   `as` alias is not nominal and is not stored there.
6. For a `:` body, checks each field declaration:
   - `mut` fields report `errIllformedField`;
   - duplicate names report `errRedeclaration`;
   - `void` fields report `errNonConcreteType`;
   - a by-value self-reference reports `errRecursiveType`;
   - an initializer must pass `isConstantExpr`, otherwise
     `errNotCompileTimeValue`;
   - a constant initializer is visited with the field type as expected and
     checked with `fits`, producing `errInvalidCast` or `errDoesNotFit` when
     appropriate.

The parser rejects malformed struct statements before sema, so the `mut` check
here is defensive. A declaration with any field error returns false; the block
continues with later statements. `resolveNominal` replaces a name-only
self-reference placeholder with its entry in `nominalTypes` when a field is
used later.

## Expression visiting

<a id="INT-SEMA-EXPR"></a>
### Expressions

| Node | Result |
|---|---|
| `Number` | `typeNumberLit` |
| `Bool` | `typeBoolLit` |
| `Symbol` | overload signature, function type, or stored symbol type; sets `grantsWrite` from `typeMutable` |
| `Binary(=)` | left must be mutable; right visited with expected inner type; result `mut inner` and left's `grantsWrite` |
| `Binary` | arithmetic/compare/boolean table, or pointer arithmetic |
| `Unary(#)` | pointer check after stripping mutable; result pointee; mutable when operand `grantsWrite` |
| `Unary(addr)` | operand must be mutable; result pointer to inner type; `grantsWrite` stays false |
| `Unary(+/-/not)` | unary table |
| `Call` | overload call or generic call |
| `Alloc` | pointer to element type |
| `ArrayLit` | slice of inferred/explicit element type |
| `Index` | slice element; `mut` element when the target grants writes |
| `SliceExpr` | slice of the target's element type |
| `Field` | slice `data`/`len`, or a declared struct field |
| `Cast` | target type after `canCast`; `typeError` when rejected |

`Node.grantsWrite` is reset to false at the start of binary, unary, alloc,
array-literal, index, range, and field visits. It is not a general
memory-ownership flag.

<a id="INT-SEMA-SYMBOLS"></a>
### Symbol resolution

A symbol first checks `symbolExists`. If absent, it emits
`errUnknownSymbol` with an optional suggestion and returns `typeError`.

If the innermost symbol is global and has function type, `getGlobalOverloads`
returns the overload table entry. One overload resolves directly and sets
`resolvedOverloadId` and `resolvedBuiltin` (`0` for a user function); more than
one emits `errAmbiguousFunctionReference`. A non-overloaded symbol returns its
stored type.

`visitExpected` is used for initializers, array elements, return values, and
call arguments. If the node is a symbol and the expected type (after stripping
mutable) is a function type, it searches global overloads for an exact
`sameType` match. A miss falls back to ordinary `visit`, which can emit the
ambiguous-reference error. A match also sets `resolvedBuiltin` when the chosen
overload is a built-in, so a first-class built-in can be emitted without an
overload id.

<a id="INT-SEMA-BINARY"></a>
### Binary checks

Assignment:

- left type must be `typeMutable`;
- right is visited with expected inner type;
- `fits` failure is reported as `errBinaryMismatch`, not `errDoesNotFit`;
- result type is `mut inner`;
- result `grantsWrite` is the left side's flag.

Pointer operands:

- `ptr + int`, `int + ptr`, and `ptr - int` return the pointer type and inherit
  the pointer operand's `grantsWrite`;
- `ptr - ptr` returns `int` when both pointer base types are identical;
- every other pointer combination emits `errBinaryMismatch`.

Scalar operands use `binResult`, which strips mutable wrappers and looks up the
pair in `binOpResult`. Unknown pairs emit `errBinaryMismatch`.

<a id="INT-SEMA-UNARY"></a>
### Unary checks

`#` and `addr` have dedicated checks. Other unary operators strip a mutable
wrapper before looking up `unOpResult`; an unknown pair emits
`errUnaryMismatch`. A `typeError` operand is propagated without another error.

<a id="INT-SEMA-CALLS"></a>
### Calls

If the callee is a symbol with more than one global overload,
`resolveOverloadCall` runs:

1. Visit all arguments without expected types.
2. Reject arity mismatches.
3. Sum `conversionCost` for each argument.
4. Keep minimum-cost candidates.
5. One candidate resolves; several emit `errAmbiguousCall`; none emit
   `errNoMatchingOverload`.
6. The diagnostic argument list uses `diagnosticTypeStr` for actual types and
   `overloadList` for candidates or all overloads.

A resolved call records both `resolvedOverloadId` and `resolvedBuiltin` on the
`Call` and on its callee symbol. Built-in overloads in `overloadList` are
rendered as `built-in <signature>` instead of printing the synthetic file id
`0`.

Otherwise the generic path visits the callee, strips a mutable wrapper, checks
that the base is `typeFunc`, checks arity, and visits each argument with the
parameter type as expected. The first argument that does not convert emits
`errArgMismatch` and aborts the call check. `isVoidCall` and `grantsWrite` are
set from the return type.

The overload path visits arguments without expected types, so an overloaded
function argument that is itself a bare overloaded name can be ambiguous
rather than selected by a parameter type.

## Allocation and arrays

<a id="INT-SEMA-MEMORY"></a>
### Allocation and arrays

`visit(Alloc)`:

1. Sets `grantsWrite = false`.
2. If in a loop context, emits `errAllocInLoop` and remembers failure.
3. Visits the count and propagates an error type.
4. An error element type returns immediately.
5. `void` element type emits `errAllocVoid`.
6. A count that does not fit `int` emits `errAllocCount`.
7. If in a loop, returns `typeError`; otherwise returns `ptr elemType`.

`visit(ArrayLit)`:

1. Sets `grantsWrite = false`.
2. If in a loop context, emits `errAllocInLoop` and sets `failed`.
3. Explicit element type: propagate an error type, reject `void`.
4. No explicit type and no elements: `errArrayTypeRequired`.
5. No explicit type and elements: infer from first; strip mutable; convert a
   literal type to `int`/`bool`; reject inferred `void`.
6. Check remaining elements with `fits`; each failure emits
   `errDoesNotFit` and sets `failed`.
7. Return `typeError` if failed, otherwise `slice elemType`.

`visit(Index)`:

1. Visits the target and strips one mutable wrapper.
2. A non-slice target emits `errSubscriptTarget`.
3. Visits the index. A non-`int` index emits `errSubscriptType`.
4. Result is the element type, wrapped in `mut` when the target
   `grantsWrite`; the node's own `grantsWrite` is copied from the target.

`visit(SliceExpr)`:

1. Visits the target and strips one mutable wrapper.
2. A target that is neither slice nor pointer emits `errSubscriptTarget`.
3. Each bound must fit `int`; otherwise `errSubscriptType`.
4. Result is `slice` of the target's element type. The node
   `grantsWrite` is copied from the target; the slice value itself is not
   mutable, so assigning the range view emits `errSliceAssignment` while
   writes through an index or through `data` remain available.

`visit(Field)`:

1. Visits the target and strips one mutable wrapper.
2. A slice target exposes `data` -> `ptr T` and `len` -> `int`. `data` copies
   the target's `grantsWrite`; `len` never grants writes. Neither is a mutable
   lvalue, so `s.data = p` and `s.len = n` are `errImmutableAssignment`.
3. A nominal type resolves through `resolveNominal`. Only a type whose
   underlying type is a `typeStruct` has fields; a nominal `=` wrapper over a
   non-struct type, an alias to a non-struct, and an unknown name all emit
   `errUnknownField`.
4. A matching field returns its type. On a mutable struct target the result is
   `mut fieldType`, so the field can be replaced; a slice field does not grant
   writes through the slice itself.
5. A type name is not implicitly dereferenced: `p.x` for `Point* p` reports
   `errUnknownField`. Write `(#p).x` instead.

`visit(Cast)`:

1. Visits the operand and returns immediately on `typeError`.
2. Calls `canCast(source, target)`. On failure it emits `errInvalidCast` with
   both diagnostic type strings and returns `typeError`.
3. On success returns the target type unchanged. `canCast` strips mutable
   wrappers, resolves nominal placeholders, and accepts at most one nominal
   boundary, plus the pointer, slice, and function cases documented in
   [SEM-TYPE-CASTS](../language/types.md#SEM-TYPE-CASTS).

## Statements and control flow

<a id="INT-SEMA-STATEMENTS"></a>
### Statements

- `Block` visits every statement, detects unreachable followers, and always
  returns true.
- `ExprStmt` discards `typeError` and returns true.
- `Branch` checks each condition and visits each body in a fresh branch scope.
- `While` checks the condition and visits the body in a loop scope.
- `Break`/`Continue` require a loop context.
- `Return` requires a function context and applies return rules.
- `FuncDecl` handles parameters, global vs nested declarations, forwards,
  overloads, body scopes, and the all-paths-return check.
- A `typeError` from a condition is still checked by `fits`, which treats it as
  compatible.

## Functions and overloads

<a id="INT-SEMA-FUNCTIONS"></a>
### Functions and overloads

`visit(FuncDecl)` first processes parameter defaults. Each default emits
`errDefaultForbidden` and is cleared from the AST. Parameter types, including
`mut`, form the function type.

- A bodyless function outside global scope emits
  `errForwardOutsideGlobal`.
- A global function name colliding with a non-function is
  `errRedeclaration`; only a function/function collision reaches the
  function-specific checks.
- A built-in is a global function symbol, so a user overload with a different
  signature is accepted. A same-signature user function reaches the duplicate
  definition path; a global variable with a built-in name is
  `errFuncRedefinition` because the built-in has no real source location for
  the redeclaration addinfo.
- A local variable or parameter may shadow a built-in name; `getGlobalOverloads`
  only consults the innermost scope.
- `findOverload` uses `sameParams`, which compares parameter types only.
- A duplicate bodyless declaration with the same return type is
  `errFuncRedefinition`; different return type is
  `errOverloadByReturnType`.
- A bodyless declaration creates an `Overload` with a new id and adds it to
  `forwardOrder`.
- A definition matching an undefined overload fills it. A return-type or
  parameter-name mismatch is `errFuncSignatureMismatch` and marks the overload
  defined so `finalize` does not also report it.
- A duplicate definition is `errFuncRedefinition` or
  `errOverloadByReturnType` by return type.
- A nested function cannot shadow a visible name and cannot be overloaded. A
  function-name collision and a duplicate nested function both use
  `errFuncRedefinition`; a collision with a variable or parameter uses
  `errRedeclaration`.

Parameters are visited in a `func-arguments` scope. The body is visited in a
`func` scope. After popping, non-void functions run `controlAllReturnPaths`.

`finalize` reports each still-undefined forward as `errUnresolvedForward`.

## Error suppression

<a id="INT-SEMA-RECOVERY"></a>
### Error suppression

`handleErrorType` returns immediately from an expression visit; `manageErrorType`
returns false from a statement visit. Declaration failures do not stop later
entries. Call checks stop after the first argument mismatch. Array literal
checks continue after element mismatches to report each one. Function argument
default errors stop body analysis because `visit(FuncDecl)` returns false
before pushing the body scope.

## Implementation

- `src/visitors/sema.nim`: all semantic logic
- `src/builtins.nim`: built-in registry seeded into the global environment
- `tests/tSema.nim`, `tests/tFunc.nim`, `tests/tPtr.nim`: executable checks
- `tests/tBuiltins.nim`: built-in resolution, overloads, and first-class values
- Language rules: [KOVY-SCOPES](../language/scopes.md#KOVY-SCOPES),
  [KOVY-CONTROL-FLOW](../language/control-flow.md#KOVY-CONTROL-FLOW)
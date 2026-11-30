# ERR-errRedeclaration

<!-- doc-id: ERR-errRedeclaration -->
<!-- kind: errRedeclaration -->
<!-- status: emitted -->
<!-- phase: parser, sema -->

<a id="ERR-errRedeclaration"></a>
## Message

Locale key: `errRedeclaration`.

```text
Redeclaring the @q0 symbol
  Last declared in file @f1, line @2
```

| Placeholder | Meaning |
|---|---|
| `@q0` | the duplicated name |
| `@f1` | file id of the earlier declaration |
| `@2` | line of the earlier declaration |

## Emitters

- `Parser.parseDecl`: the same name appears twice inside one variable
  declaration group.
- `Parser.parseTypeDecl`: the declared type name is already registered in the
  parser's `TypeTracker`. The addinfo uses the earlier declaration's token.
- `Sema.visit(Decl)`: the name already exists in the current lexical scope, or
  the current scope's type table already contains it.
- `Sema.visit(FuncDecl)`, while visiting parameter declarations: duplicate
  parameter names in the parameter scope use the same `Decl` path.
- `Sema.visit(FuncDecl)`: the function name is in the current scope's type
  table.
- `Sema.visit(TypeDecl)`: a value or function with the same spelling is
  already in the current scope's symbol table.
- `Sema.visit(FuncDecl)`, `rejectNonFunctionName`: a global or nested function
  declaration collides with a visible non-function symbol.

`rejectNonFunctionName` reports this kind. A collision between two functions
uses `ERR-errFuncRedefinition` instead.

## Triggers

<a id="TRG-errRedeclaration-parser-group"></a>
### TRG-errRedeclaration-parser-group

<!-- expect-errors: errRedeclaration -->
```kovy
int x = 1, x = 2
```

The parser detects the duplicate before building a usable declaration and
returns an invalid statement. The earlier token supplies the addinfo.

<a id="TRG-errRedeclaration-duplicate-type"></a>
### TRG-errRedeclaration-duplicate-type

<!-- expect-errors: errRedeclaration -->
```kovy
type UserID = int
type UserID = bool
```

`parseTypeDecl` checks the `TypeTracker` before parsing the body. The earlier
type declaration supplies the file and line in the addinfo.

<a id="TRG-errRedeclaration-same-scope"></a>
### TRG-errRedeclaration-same-scope

<!-- expect-errors: errRedeclaration -->
```kovy
int x = 1
int x = 2
```

The second declaration sees the first in the current global scope. Sema still
inserts the new symbol after reporting the error.

<a id="TRG-errRedeclaration-duplicate-parameter"></a>
### TRG-errRedeclaration-duplicate-parameter

<!-- expect-errors: errRedeclaration -->
```kovy
int f(int a, a):
  return a
```

Each parameter name becomes a separate `Decl`, so the parser does not catch
this; the parameter scope does.

<a id="TRG-errRedeclaration-variable-after-function"></a>
### TRG-errRedeclaration-variable-after-function

<!-- expect-errors: errRedeclaration -->
```kovy
int f():
  return 1
int f = 1
```

The variable declaration checks the current scope and finds the function
symbol. This is the ordinary declaration path, not the function-specific
checks.

<a id="TRG-errRedeclaration-function-after-variable"></a>
### TRG-errRedeclaration-function-after-variable

<!-- expect-errors: errRedeclaration -->
```kovy
int f = 1
int f():
  return 1
```

The function's name collides with a variable. `rejectNonFunctionName` reports
this kind, not `errFuncRedefinition`.

<a id="TRG-errRedeclaration-nested-function-after-variable"></a>
### TRG-errRedeclaration-nested-function-after-variable

<!-- expect-errors: errRedeclaration -->
```kovy
void outer():
  int g = 1
  void g():
    int x = 1
```

A nested function may not shadow a visible variable; this collision also uses
`rejectNonFunctionName`.

<a id="TRG-errRedeclaration-same-branch"></a>
### TRG-errRedeclaration-same-branch

<!-- expect-errors: errRedeclaration -->
```kovy
if true:
  int x = 1
  int x = 2
```

Branch scopes are ordinary lexical scopes for duplicate detection.

<a id="TRG-errRedeclaration-type-after-value"></a>
### TRG-errRedeclaration-type-after-value

<!-- expect-errors: errRedeclaration -->
```kovy
int X = 1
type X = int
```

A type and a value share one namespace inside a scope. The value's token
supplies the addinfo.

<a id="TRG-errRedeclaration-value-after-type"></a>
### TRG-errRedeclaration-value-after-type

<!-- expect-errors: errRedeclaration -->
```kovy
type X = int
int X = 1
```

The declaration path checks `currentScope.typeTable` before inserting the
symbol.

<a id="TRG-errRedeclaration-function-after-type"></a>
### TRG-errRedeclaration-function-after-type

<!-- expect-errors: errRedeclaration -->
```kovy
type F = int
int F():
  return 1
```

`FuncDecl` checks the type table before overload processing and returns
immediately.

## Near misses

- A body local may shadow a parameter in the current implementation.
- A branch or loop local may shadow an outer name.
- A nested function may not shadow any visible name: a variable or parameter
  collision is this error, and a function collision is
  `errFuncRedefinition`.
- Two global functions with the same name use function-specific checks, not
  this error.
- A nested value declaration may shadow an outer type name. Sema checks the
  current scope's type table, not its parent's; the parser's type name stays
  file-scoped but no longer collides with a value in a nested scope. A nested
  *type* declaration is not allowed at all and reports
  `ERR-errTypeOutsideGlobal`.
- Type names themselves are unique per file. A second `type X` after a
  successful declaration is caught by the parser before sema runs; a failed
  struct declaration removes its name and may be redeclared.

<!-- expect-errors: OK -->
```kovy
type X = int
void f():
  int X = 1
```

## Cascades

The parser duplicate aborts the declaration group and recovers to the next
separator, so no symbol is introduced by that group. The sema duplicate still
inserts the new symbol. In both cases the initializer is checked before the
duplicate check, so an initializer error can appear before this error.

## Tests

- `tests/tFunc.nim`: nested function conflicts
- `tests/tSema.nim`: scopes, shadowing, and type/value collisions

## Related

- [SEM-DECL-RULES](../language/declarations.md#SEM-DECL-RULES)
- [SEM-SCOPE-SHADOWING](../language/scopes.md#SEM-SCOPE-SHADOWING)
- [ERR-errFuncRedefinition](errFuncRedefinition.md#ERR-errFuncRedefinition)
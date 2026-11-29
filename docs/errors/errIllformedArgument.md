# ERR-errIllformedArgument

<!-- doc-id: ERR-errIllformedArgument -->
<!-- kind: errIllformedArgument -->
<!-- status: emitted -->
<!-- phase: parser -->

<a id="ERR-errIllformedArgument"></a>
## Message

Locale key: `errIllformedArgument`.

```text
The argument must be a valid symbol declaration, not a function.
```

No placeholders and no addinfo.

## Emitters

- `parseFuncDecl` in `src/parser/parser.nim`: after a parameter name, when the
  next token is `(`. This is the shape of a function declaration such as
  `int b()`, not a symbol declaration such as `int b`.

The parser reports the error on the `(` token and replaces the malformed
parameter with an invalid statement. A missing comma between parameters is a
different diagnostic, `ERR-errSyntax`.

## Triggers

<a id="TRG-errIllformedArgument-function-parameter"></a>
### TRG-errIllformedArgument-function-parameter

<!-- expect-errors: errIllformedArgument -->
```kovy
int a(int b()):
  return 0
```

The parameter list contains `int b()`, which a reader can mistake for a
function declaration. A parameter is a symbol declaration: the type comes
first and the name follows. To declare a function-typed parameter, write the
function type before the name:

<!-- expect-errors: OK -->
```kovy
int a(int() b):
  return 0
```

## Near misses

- `int a(int b bool c):` has a missing comma and produces `ERR-errSyntax`, not
  this error.
- A malformed parameter type produces `ERR-errTypeSyntax`.
- A default parameter value is accepted by the parser and rejected by sema as
  `ERR-errDefaultForbidden`.
- A duplicate parameter name is reported as `ERR-errRedeclaration`.

## Cascades

None: the branch returns an invalid statement, and parser recovery skips to the
next statement separator. Sema normally adds nothing for the invalid node.

## Tests

- `tests/tFunc.nim`: "function declaration in a parameter list is rejected".

## Related

- [KOVY-ERRORS-INDEX](index.md#KOVY-ERRORS-INDEX)
- [SYN-FUNC-PARAMS](../language/functions.md#SYN-FUNC-PARAMS)
- [INT-ERROR-STATUS](../internals/error-system.md#INT-ERROR-STATUS)
- [ERR-errSyntax](errSyntax.md#ERR-errSyntax)
- [ERR-errTypeSyntax](errTypeSyntax.md#ERR-errTypeSyntax)
- [ERR-errDefaultForbidden](errDefaultForbidden.md#ERR-errDefaultForbidden)
- [ERR-errRedeclaration](errRedeclaration.md#ERR-errRedeclaration)
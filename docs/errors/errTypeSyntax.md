# ERR-errTypeSyntax

<!-- doc-id: ERR-errTypeSyntax -->
<!-- kind: errTypeSyntax -->
<!-- status: emitted -->
<!-- phase: parser -->

<a id="ERR-errTypeSyntax"></a>
## Message

Locale key: `errTypeSyntax`.

```text
Syntax error for a type
```

No placeholders and no addinfo.

## Emitters

- `Parser.parseType`: the first token of a type is not `int`, `bool`, `void`,
  or an identifier already registered by a `type` declaration. It reports this
  error, skips to the next separator, and returns `typeError`.

That emitter is reached from declaration types (only after a token already
passed `isType`), function parameter types, function return types, function
type argument types, `alloc` element types, array `of T` element types, and the
target type of an `as` cast. A type name is accepted only after its `type`
declaration has been parsed; an undeclared identifier in a type position is
this error.

## Triggers

<a id="TRG-errTypeSyntax-alloc-element"></a>
### TRG-errTypeSyntax-alloc-element

<!-- expect-errors: errTypeSyntax -->
```kovy
int* p = alloc 1 of x
```

`alloc` accepts any expression as its count, so `1` is valid; `x` is not a
type. Sema never sees a valid element type.

<a id="TRG-errTypeSyntax-array-element"></a>
### TRG-errTypeSyntax-array-element

<!-- expect-errors: errTypeSyntax -->
```kovy
int[] p = [] of x
```

The explicit array element type must be a valid type, such as `int` or a type
name declared earlier.

<a id="TRG-errTypeSyntax-function-type-argument"></a>
### TRG-errTypeSyntax-function-type-argument

<!-- expect-errors: errTypeSyntax, errSyntax -->
```kovy
int(x) f
```

The function type parser enters `parseType` for its argument and gets `x`.
After recovery, the declaration parser also fails to find the declared name.

<a id="TRG-errTypeSyntax-parameter-type"></a>
### TRG-errTypeSyntax-parameter-type

<!-- expect-errors: errTypeSyntax, errSyntax -->
```kovy
int f(1):
  return 1
```

A parameter must start with a type; `1` is not one. Recovery consumes to the
end of the parameter line, and the parser then fails to find the expected
identifier.

## Near misses

- `void` is syntactically a valid type even in positions where sema or code
  generation later rejects it.
- A name declared earlier with `type` is a valid type. For example,
  `type UserID = int` followed by `int* p = alloc 1 of UserID` is accepted by
  the parser. Using the name before its declaration is not.
- An alias `type X as T` makes `X` a valid type spelling because the parser
  stores the target type under that name.
- Inside a `type X:` body, the parser installs a name-only placeholder before
  parsing fields. A self-reference such as `User* next` or `User[] friends` is
  therefore valid; a by-value `User id` parses and reaches
  `ERR-errRecursiveType` in sema.
- A struct field line that starts with an unknown identifier reports this error
  once, then recovery skips to the end of that field line. This avoids an
  indentation cascade into the next field. The enclosing struct declaration is
  discarded and its name is removed from the tracker, so a later
  `type X = int` can reuse the name. Using the discarded struct name before
  that point is parsed as an expression rather than a type; `S s` reports
  `ERR-errSyntax` at `s`.
- `mut int` is not a type syntax form at declaration level. `mut` before a
  type starts an expression statement and normally produces
  `ERR-errStatementExpected` instead.
- A missing type after `of` at end of line is also `errTypeSyntax`, because
  the next token is not a base type.

## Cascades

Recovery skips to an `EOS`, so `errTypeSyntax` is often the only diagnostic.
When the failed type belongs to a parameter list or function type, the parser
can then emit `errSyntax` for a now-missing identifier or closing token. Sema
receives `typeError` and suppresses further type errors.

## Tests

- `tests/tTypes.nim`: valid primitive, pointer, and function type syntax
- Documentation reproducers: above

## Related

- [SYN-TYPE-SYNTAX](../language/types.md#SYN-TYPE-SYNTAX)
- [SYN-GRAMMAR-TYPES](../language/grammar.md#SYN-GRAMMAR-TYPES)
- [ERR-errSyntax](errSyntax.md#ERR-errSyntax)
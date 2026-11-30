# ERR-errNotCompileTimeValue

<!-- doc-id: ERR-errNotCompileTimeValue -->
<!-- kind: errNotCompileTimeValue -->
<!-- status: emitted -->
<!-- phase: sema -->

<a id="ERR-errNotCompileTimeValue"></a>
## Message

Locale key: `errNotCompileTimeValue`.

```text
Initializer for field @q0 is not a compile-time value
  Use a literal or a constant expression
```

| Placeholder | Meaning |
|---|---|
| `@q0` | the field name, attached to the field token |

The addinfo is always present.

## Emitters

- `Sema.visit(TypeDecl)`: a field declaration has an initializer and
  `isConstantExpr(entry.value)` returns false.

`isConstantExpr` accepts:

- number and boolean literals;
- unary `+`, `-`, and `not` over constant expressions;
- binary arithmetic, comparison, and boolean expressions whose operands are
  constant, excluding assignment;
- `as` casts of constant expressions.

It rejects symbols, calls, indexing, field access, slices, `alloc`, and array
literals.

## Triggers

<a id="TRG-errNotCompileTimeValue-symbol"></a>
### TRG-errNotCompileTimeValue-symbol

<!-- expect-errors: errNotCompileTimeValue -->
```kovy
type Point:
  int x = missing
```

The check runs before the initializer is visited, so it does not also report
`ERR-errUnknownSymbol`.

<a id="TRG-errNotCompileTimeValue-call"></a>
### TRG-errNotCompileTimeValue-call

<!-- expect-errors: errNotCompileTimeValue -->
```kovy
int f():
  return 1

type Point:
  int x = f()
```

Function calls are not compile-time values, even when the function is pure.

<a id="TRG-errNotCompileTimeValue-global"></a>
### TRG-errNotCompileTimeValue-global

<!-- expect-errors: errNotCompileTimeValue -->
```kovy
int g = 1

type Point:
  int x = g
```

Variables are not constants. Kovy has no `const` declaration, so only literal
expressions can initialize a field.

<a id="TRG-errNotCompileTimeValue-array"></a>
### TRG-errNotCompileTimeValue-array

<!-- expect-errors: errNotCompileTimeValue -->
```kovy
type Point:
  int[] xs = [1, 2]
```

Array literals allocate at run time; they are not compile-time constants.

## Near misses

- A literal is accepted.
- Arithmetic and boolean constants are accepted:
  `int x = 10 + 2` and `bool flag = not false`.
- A constant initializer is still type-checked: `int x = true` reports
  `ERR-errDoesNotFit`.
- A constant initializer with a bad cast reports `ERR-errInvalidCast`. The cast
  yields `typeError`, which is compatible with the field type, so no second
  error is added.
- A non-constant initializer stops only that field's checks. Other fields in
  the same struct are still checked.

<!-- expect-errors: OK -->
```kovy
type Point:
  int x = 10
```

## Cascades

When the initializer is not constant, sema reports this error and skips
visiting the expression. Expressions inside it therefore cannot produce
`ERR-errUnknownSymbol`, `ERR-errInvalidCast`, or `ERR-errDoesNotFit`. The
declaration itself remains registered; the error only rejects that field's
initializer.

Nimgen never runs after this error, so a non-constant default never reaches
generated code. Constant defaults are copied into an object constructor when a
variable of the struct type is declared without an initializer.

## Tests

- `tests/tSema.nim`: constant, non-constant, ill-typed, and bad-cast field
  initializers
- `tests/tNimgen.nim`: defaults applied as constructors

## Related

- [SEM-TYPE-FIELD-DEFAULTS](../language/types.md#SEM-TYPE-FIELD-DEFAULTS)
- [ERR-errInvalidCast](errInvalidCast.md#ERR-errInvalidCast)
- [ERR-errDoesNotFit](errDoesNotFit.md#ERR-errDoesNotFit)
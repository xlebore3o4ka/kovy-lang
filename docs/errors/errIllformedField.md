# ERR-errIllformedField

<!-- doc-id: ERR-errIllformedField -->
<!-- kind: errIllformedField -->
<!-- status: emitted -->
<!-- phase: parser, sema -->

<a id="ERR-errIllformedField"></a>
## Message

Locale key: `errIllformedField`.

```text
Invalid struct field declaration @q0
  A field is written as `type name` with an optional constant initializer; `mut`, functions, and type declarations are not allowed
```

| Placeholder | Meaning |
|---|---|
| `@q0` | the offending field or statement name |

The addinfo is always present.

## Emitters

- `Parser.parseTypeDecl`: a declaration entry inside a `type X:` body has
  `mut`. One diagnostic is reported per entry.
- `Parser.parseTypeDecl`: a statement inside a `type X:` body is not a
  declaration. This covers function declarations and nested `type`
  declarations.
- `Sema.visit(TypeDecl)`: a declaration entry inside a struct body still has
  `mut`. This is a defensive duplicate of the parser check; a source program
  normally stops at the parser first.

The parser marks the whole declaration invalid after reporting this error,
removes the type name from the `TypeTracker`, and returns an error-typed
`TypeDecl`. The declaration therefore does not reserve its name and a later
declaration may reuse it.

## Triggers

<a id="TRG-errIllformedField-mut"></a>
### TRG-errIllformedField-mut

<!-- expect-errors: errIllformedField -->
```kovy
type S:
  int mut x
```

A field has no mutability of its own. Whether a field may be assigned is
decided by the mutability of the struct variable, as in `S mut s`.

<a id="TRG-errIllformedField-function"></a>
### TRG-errIllformedField-function

<!-- expect-errors: errIllformedField -->
```kovy
type S:
  int f():
    return 1
```

A struct body contains fields only. Methods are not part of the language.

<a id="TRG-errIllformedField-nested-type"></a>
### TRG-errIllformedField-nested-type

<!-- expect-errors: errIllformedField -->
```kovy
type S:
  type Inner = int
```

Nested type declarations are not fields. Declare both types at global scope
instead.

<a id="TRG-errIllformedField-grouped-mut"></a>
### TRG-errIllformedField-grouped-mut

<!-- expect-errors: errIllformedField, errIllformedField -->
```kovy
type S:
  int mut x, y
```

The parser reports one diagnostic per entry in a grouped declaration.

## Near misses

- `type S:` followed by `int x` is a valid field.
- Grouped fields are valid: `type S:` followed by `int x, y` declares two
  fields. Each name still needs a unique spelling.
- A field initializer is allowed if it is a constant expression:
  `type S:` followed by `int x = 1 + 2`.
- `S mut s` is valid and makes the fields of the variable writable. `mut`
  belongs to the variable, not to the field declaration.
- An unknown type in a field position reports `ERR-errTypeSyntax` instead, and
  the declaration does not reserve its name.
- A duplicate field name in an otherwise well-formed struct reports
  `ERR-errRedeclaration` from sema.

## Cascades

The parser returns an error-typed declaration and removes the name from the
tracker. Sema ignores the error-typed `TypeDecl`, so no field-type diagnostics
follow for the same declaration. If the name was removed successfully, a later
`type S = int` is accepted. Using `S` before redeclaring it is parsed as an
expression because the type name is gone; for example, `S s` reports
`ERR-errSyntax` at `s`, not a type error.

## Tests

- `tests/tSema.nim`: `mut` on a field and unknown field types
- `tests/tSema.nim`: a failed declaration does not reserve its name

## Related

- [SYN-TYPE-STRUCT](../language/types.md#SYN-TYPE-STRUCT)
- [SEM-TYPE-FIELDS](../language/types.md#SEM-TYPE-FIELDS)
- [ERR-errTypeSyntax](errTypeSyntax.md#ERR-errTypeSyntax)
- [ERR-errRedeclaration](errRedeclaration.md#ERR-errRedeclaration)
# ERR-errTypeOutsideGlobal

<!-- doc-id: ERR-errTypeOutsideGlobal -->
<!-- kind: errTypeOutsideGlobal -->
<!-- status: emitted -->
<!-- phase: sema -->

<a id="ERR-errTypeOutsideGlobal"></a>
## Message

Locale key: `errTypeOutsideGlobal`.

```text
Type @q0 can only be declared at global scope
```

| Placeholder | Meaning |
|---|---|
| `@q0` | the declared type name, attached to the `type` declaration token |

No addinfo.

## Emitters

- `Sema.visit(TypeDecl)`: the declaration appears in a scope whose `isGlobal`
  flag is false.

The check is the first semantic action for a successfully parsed type
declaration. It therefore runs before name-collision checks, field checks, or
self-reference resolution. The parser has already registered the name in its
file-scoped `TypeTracker`, so later type positions still resolve, but the
declaration itself is rejected and nimgen is not run.

## Triggers

<a id="TRG-errTypeOutsideGlobal-function-body"></a>
### TRG-errTypeOutsideGlobal-function-body

<!-- expect-errors: errTypeOutsideGlobal -->
```kovy
void run():
  type Local = int
```

A function body is a local scope, so the declaration is rejected even though
the enclosing function is at global scope.

<a id="TRG-errTypeOutsideGlobal-branch"></a>
### TRG-errTypeOutsideGlobal-branch

<!-- expect-errors: errTypeOutsideGlobal -->
```kovy
if true:
  type Local = int
```

Each branch of an `if` opens a nested scope. A type declaration there is not at
global scope.

<a id="TRG-errTypeOutsideGlobal-loop"></a>
### TRG-errTypeOutsideGlobal-loop

<!-- expect-errors: errTypeOutsideGlobal -->
```kovy
while false:
  type Local = int
```

A loop body is also a nested scope.

## Near misses

- `type X = T`, `type X as T`, and `type X:` are all valid at global scope.
- A local variable or function may still shadow a global type name; only a
  nested **type declaration** is rejected.
- A type declaration inside a struct body is reported by the parser as
  `ERR-errIllformedField`, not as this error.
- A bodyless nested function is `ERR-errForwardOutsideGlobal`; the declaration
  kinds have separate scope rules.

## Cascades

The visitor returns false immediately. The enclosing block continues to be
visited, and other diagnostics in later statements are still reported. Because
the declaration is rejected before registration in sema, no nominal type entry
is created for it and its fields are not checked. The generated program is not
produced while this error is present.

## Tests

- `tests/tSema.nim`: type declaration in a function body, a branch, and a loop
  body

## Related

- [SEM-TYPE-DECL](../language/types.md#SEM-TYPE-DECL)
- [SYN-TYPE-DECL](../language/types.md#SYN-TYPE-DECL)
- [ERR-errForwardOutsideGlobal](errForwardOutsideGlobal.md#ERR-errForwardOutsideGlobal)
- [ERR-errIllformedField](errIllformedField.md#ERR-errIllformedField)
# ERR-errRecursiveType

<!-- doc-id: ERR-errRecursiveType -->
<!-- kind: errRecursiveType -->
<!-- status: emitted -->
<!-- phase: sema -->

<a id="ERR-errRecursiveType"></a>
## Message

Locale key: `errRecursiveType`.

```text
Type @q0 contains itself by value
  A recursive field must be behind a pointer or a slice
```

| Placeholder | Meaning |
|---|---|
| `@q0` | the declared type name, attached to the field token |

The addinfo is always present.

## Emitters

- `Sema.visit(TypeDecl)`: a field of the declaration being visited satisfies
  `containsByValue(fieldType, declaredName)`.

`containsByValue` looks through one mutable wrapper and through nominal
wrappers. It stops at indirection:

| Field type | Contains the declared name by value? |
|---|---|
| `User` | yes |
| `User*` | no |
| `User[]` | no |
| `User(User)` | no |
| `struct` containing `User` | yes (structs are stored in place) |

A by-value field would make the struct infinitely large, so the declaration is
rejected. One diagnostic is reported per offending entry in a grouped field
declaration.

## Triggers

<a id="TRG-errRecursiveType-direct"></a>
### TRG-errRecursiveType-direct

<!-- expect-errors: errRecursiveType -->
```kovy
type User:
  User id
```

The field stores a whole `User` inside a `User`. The diagnostic is attached to
the field name but reports the declared type name in `@q0`.

<a id="TRG-errRecursiveType-grouped"></a>
### TRG-errRecursiveType-grouped

<!-- expect-errors: errRecursiveType, errRecursiveType -->
```kovy
type User:
  User a, b
```

Each entry is checked independently, so a grouped field produces one error per
name.

## Near misses

- A pointer field breaks the cycle.
- A slice field also breaks the cycle: `User[] friends`.
- A function-type field breaks it because the function value is not stored
  inline: `User(User) callback`.
- A field of a different nominal type is not recursive by itself:
  `type Inner: int x` followed by `type User:` with `Inner id` is accepted.
- Mutual by-value recursion would have the same problem, but the parser has no
  forward type references, so two structs cannot contain each other by value.
- A recursive pointer must still be initialized before it is dereferenced.
  `#u.next` reads through an uninitialized pointer and lifetime analysis
  reports `ERR-errUnknownLifetime`. Set the pointer first, for example
  `u.next = addr u`.

<!-- expect-errors: OK -->
```kovy
type User:
  User* next
  int value
```

## Cascades

The declaration still registers its name before fields are checked, so later
uses of the type do not report `ERR-errTypeSyntax`. Sema continues with the
remaining fields. A later field that is also by value gets its own
`errRecursiveType`. Since the declaration failed, nimgen is not run.

## Tests

- `tests/tSema.nim`: direct, indirect-by-value, pointer, slice, and function
  recursion
- `tests/tLifetime.nim`: storing and returning a self-pointer

## Related

- [SEM-TYPE-RECURSIVE](../language/types.md#SEM-TYPE-RECURSIVE)
- [SEM-TYPE-FIELDS](../language/types.md#SEM-TYPE-FIELDS)
- [ERR-errUnknownLifetime](errUnknownLifetime.md#ERR-errUnknownLifetime)
- [ERR-errNonConcreteType](errNonConcreteType.md#ERR-errNonConcreteType)
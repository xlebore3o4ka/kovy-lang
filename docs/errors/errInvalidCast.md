# ERR-errInvalidCast

<!-- doc-id: ERR-errInvalidCast -->
<!-- kind: errInvalidCast -->
<!-- status: emitted -->
<!-- phase: sema -->

<a id="ERR-errInvalidCast"></a>
## Message

Locale key: `errInvalidCast`.

```text
Cannot cast type @c0 to type @c1
```

| Placeholder | Meaning |
|---|---|
| `@c0` | source type string, via `diagnosticTypeStr` |
| `@c1` | target type string, via `diagnosticTypeStr` |

No addinfo.

## Emitters

- `Sema.visit(Cast)`: `canCast(sourceType, node.typ)` returns false. This is the
  only emitter. The same path checks a cast used as a struct field
  initializer, because field initializers are visited as ordinary expressions.

`canCast` strips one mutable wrapper from each side, resolves self-reference
placeholders, and then accepts only these cases:

| Source | Target | Accepted when |
|---|---|---|
| error type | anything | recovery |
| same type | same type | always |
| any value | nominal type `X` | a literal fits `X`'s underlying type, or the source equals the underlying type |
| nominal type `X` | any type | the target equals `X`'s underlying type |
| literal | concrete type | normal `fits` rules |
| pointer | pointer | pointee types may differ |
| slice | slice | element types are the same |
| function | function | signatures are the same |
| `void` | anything | never |
| anything | `void` | never |

A cast crosses at most one nominal boundary. Casting a nominal type back to its
underlying type, or from the underlying type to the nominal type, is valid;
nesting two boundaries requires two casts.

## Triggers

<a id="TRG-errInvalidCast-primitive"></a>
### TRG-errInvalidCast-primitive

<!-- expect-errors: errInvalidCast -->
```kovy
int x = 1
bool flag = x as bool
```

`int` and `bool` are unrelated concrete types. There is no bit-level escape
hatch at the source level.

<a id="TRG-errInvalidCast-slice-element"></a>
### TRG-errInvalidCast-slice-element

<!-- expect-errors: errInvalidCast -->
```kovy
int[] p = [1, 2]
bool[] q = p as bool[]
```

Slice casts preserve the element type. They can drop a nominal wrapper, but
they cannot reinterpret the storage.

<a id="TRG-errInvalidCast-void-target"></a>
### TRG-errInvalidCast-void-target

<!-- expect-errors: errInvalidCast -->
```kovy
int x = 1 as void
```

`void` is not a value type, so neither direction of a cast can target it.

<a id="TRG-errInvalidCast-two-boundaries"></a>
### TRG-errInvalidCast-two-boundaries

<!-- expect-errors: errInvalidCast -->
```kovy
type A = int
type B = A
B value = 1 as B
```

`B`'s underlying type is `A`, another nominal type, so a literal cannot reach
it in one step. The valid forms are `(1 as A) as B`, or a direct cast from an
`A` value.

<a id="TRG-errInvalidCast-field-initializer"></a>
### TRG-errInvalidCast-field-initializer

<!-- expect-errors: errInvalidCast -->
```kovy
type Point:
  int x = 1 as bool
```

The field initializer is constant, so it passes the compile-time check, but
the cast itself is invalid.

## Near misses

- `int* p = alloc 1 of int` followed by `bool* q = p as bool*` is accepted:
  pointer casts may change the pointee type.
- `int[] p = [1, 2]` followed by `int[] q = p as int[]` is accepted, but the
  cast is emitted as an identity because the types are already equal.
- An alias cast such as `type Flag as bool` followed by `true as Flag` is an
  identity: the alias is literally `bool`.
- A successful cast to `X` yields `X`, not its underlying type, so it fits only
  `X` (or an explicit cast back).
- Pointer and function casts are compile-time only. Kovy does not check that
  the resulting pointer or function is used safely.

## Cascades

A failed cast returns `typeError`. `fits` treats an error type as compatible,
so the enclosing declaration, return, or field check does not add
`ERR-errDoesNotFit` or `ERR-errBinaryMismatch`. Sema continues after the error,
so a later statement can produce further diagnostics.

## Tests

- `tests/tSema.nim`: pointer, slice, primitive, and nominal casts
- `tests/tNimgen.nim`: emitted `cast[...]` forms and identity casts

## Related

- [SYN-EXPR-CAST](../language/expressions.md#SYN-EXPR-CAST)
- [SEM-TYPE-CASTS](../language/types.md#SEM-TYPE-CASTS)
- [ERR-errDoesNotFit](errDoesNotFit.md#ERR-errDoesNotFit)
- [ERR-errNotCompileTimeValue](errNotCompileTimeValue.md#ERR-errNotCompileTimeValue)
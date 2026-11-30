# Slices

<!-- doc-id: KOVY-SLICES -->
<!-- status: current -->

<a id="KOVY-SLICES"></a>
A slice `T[]` is a bounds-checked view of contiguous storage. Its runtime
layout is:

```text
KovySlice[T] = { len: int; data: ptr T }
```

A slice does not own its storage. Array literals allocate stack storage and
return a slice over it; `alloc` returns `T*`, and a pointer becomes a slice by
ranging it. Slices are reference values for lifetime analysis: returning or
storing a slice that views a local frame is rejected.

## Types

`T[]` is a type suffix, just like `T*`:

```kovy
int[] numbers
int[][] matrix
int[]* pointerToSlice
```

`int[]` and `int*` are distinct types. There is no implicit conversion in
either direction:

```kovy
int[] s = [1, 2]
int* p = s.data
int[] again = p[0..s.len]
```

- `s.data` converts a slice to a pointer.
- `p[s..e]` converts a pointer range to a slice.

## Indexing

<a id="SYN-SLICE-INDEX"></a>
### Index expression

Index expressions are slice-only:

```ebnf
index = postfix "[" expression "]" ;
```

```kovy
int[] s = [10, 20, 30]
int second = s[1]
```

The index must fit `int`. A pointer has no `[]` operator; use pointer
arithmetic and `#`:

```kovy
int* p = alloc 3 of int
int second = #(p + 1)
```

The result of indexing a slice is the element type. When the slice grants
write access, the result is writable:

```kovy
int[] mut s = [10, 20, 30]
s[1] = 21
```

An immutable slice permits reading but not writing:

<!-- expect-errors: errImmutableAssignment -->
```kovy
int[] s = [10, 20, 30]
s[1] = 21
```

## Ranges

<a id="SYN-SLICE-RANGE"></a>
### Range expression

A range creates a sub-slice. It works on slices and pointers:

```ebnf
range = postfix "[" expression ".." expression "]" ;
```

The start is inclusive and the finish is exclusive.

```kovy
int[] s = [10, 20, 30, 40]
int[] middle = s[1..3]
int first = middle[0]
```

`middle.len` is `2`, and `middle[0]` is `20`. Empty ranges such as `s[1..1]`
are valid and produce a zero-length slice.

A pointer range has no upper bound because a pointer does not carry a length:

```kovy
int* p = alloc 4 of int
int[] view = p[1..4]
```

The sub-slice views the same storage. Writing through a sub-slice of a mutable
slice is allowed; assigning the sub-slice view itself is not:

```kovy
int[] mut s = [10, 20, 30]
s[1..3][0] = 99
```

<!-- expect-errors: errSliceAssignment -->
```kovy
int[] mut s = [10, 20, 30]
int[] t = [1, 2]
s[1..3] = t
```

A range is a temporary view, not a storage location. To replace elements,
assign through indexes or copy element by element. A `mut` slice variable can
still be rebound to another slice value: `s = t` is accepted when `s` is
declared `int[] mut s`.

## Fields

<a id="SEM-SLICE-FIELDS"></a>
### `data` and `len`

Slices expose two built-in fields:

| Field | Type | Writable? | Meaning |
|---|---|---|---|
| `data` | `T*` | no | pointer to the first element |
| `len` | `int` | no | number of visible elements |

Declared `type X:` structs expose their own named fields as well; see
[SEM-TYPE-FIELDS](types.md#SEM-TYPE-FIELDS). A struct field is resolved through
the nominal type, while `data` and `len` are the only fields of a slice.

```kovy
int[] s = [10, 20, 30]
println(s.len)
int first = #(s.data + 0)
```

The fields themselves are read-only. `s.data = p` and `s.len = n` are
`ERR-errImmutableAssignment`. `data` still carries the write permission of the
slice, so a writable slice can write through it:

```kovy
int[] mut s = [10, 20, 30]
#(s.data + 1) = 21
```

An immutable slice does not permit this write:

<!-- expect-errors: errImmutableAssignment -->
```kovy
int[] s = [10, 20, 30]
#(s.data + 1) = 21
```

Unknown slice fields and fields on types without fields are
`ERR-errUnknownField`:

<!-- expect-errors: errUnknownField -->
```kovy
int[] s = [1, 2]
int n = s.size
```

## Bounds

<a id="SEM-SLICE-BOUNDS"></a>
### Runtime checks

Slice bounds are checked at runtime:

- index: `0 <= i < len`, otherwise `IndexDefect`;
- slice range: `0 <= start <= finish <= len`, otherwise `RangeDefect`;
- pointer range: `start >= 0` and `finish >= start`, otherwise `RangeDefect`.
  There is no upper bound for a pointer range.

```kovy
int[] s = [1, 2, 3]
println(s[0..3].len)
println(s[3..3].len)
```

<!-- expect-errors: OK -->
```kovy
int[] s = [1, 2]
int x = s[2]
```

The last snippet type-checks; the bounds failure is a runtime
`IndexDefect`. Defects are Nim exceptions, not the `assert` diagnostic path.

## Mutability and lifetime

A slice expression inherits write permission from its target:

- `s[i]` is writable only when `s` is a mutable slice;
- `s[a..b]` grants writes only when `s` is mutable; the range itself remains
  a view and cannot be assigned;
- `s.data` grants writes only when `s` is mutable;
- `s.len` never grants writes.

Slices are reference values. A slice over a local frame cannot escape:

<!-- expect-errors: errReturnLocalPointer -->
```kovy
int[] make():
  int[] s = [1, 2]
  return s
```

<!-- expect-errors: errStoreLocalPointer -->
```kovy
int[] mut g = [0]
void store():
  int[] s = [1, 2]
  g = s
```

A slice parameter refers to caller-owned memory and can be returned:

<!-- expect-errors: OK -->
```kovy
int[] identity(int[] s):
  return s
```

## Address and allocation

`addr` is unchanged: it takes the address of a mutable symbol or lvalue. It is
not a slice conversion. `addr s` on a mutable slice has type `T[]*`:

```kovy
int[] mut s = [1, 2]
int[]* p = addr s
```

`alloc` remains `T*`, and a range turns it into a slice:

```kovy
int* p = alloc 4 of int
int[] s = p[0..4]
```

## Restrictions

<a id="SEM-SLICE-RULES"></a>
- `p[i]` on a pointer is `ERR-errSubscriptTarget`; use `#(p + i)`.
- A non-slice range target is `ERR-errSubscriptTarget`.
- A non-int index or range bound is `ERR-errSubscriptType`.
- Assigning a range view is `ERR-errSliceAssignment`; assign its elements
  instead. Field assignment is `ERR-errImmutableAssignment`.
- Fields exist only on slices. `ERR-errUnknownField` covers other targets.
- Slices never own or free storage. The backing storage follows the same
  stack-lifetime rules as `alloc` and array literals.

## Diagnostics

- [ERR-errSliceAssignment](../errors/errSliceAssignment.md#ERR-errSliceAssignment)
- [ERR-errSubscriptTarget](../errors/errSubscriptTarget.md#ERR-errSubscriptTarget)
- [ERR-errSubscriptType](../errors/errSubscriptType.md#ERR-errSubscriptType)
- [ERR-errUnknownField](../errors/errUnknownField.md#ERR-errUnknownField)
- [ERR-errImmutableAssignment](../errors/errImmutableAssignment.md#ERR-errImmutableAssignment)
- [ERR-errReturnLocalPointer](../errors/errReturnLocalPointer.md#ERR-errReturnLocalPointer)
- [ERR-errStoreLocalPointer](../errors/errStoreLocalPointer.md#ERR-errStoreLocalPointer)

## Tests

- `tests/tSlice.nim`: slice syntax, sema, nimgen, lifetime, and runtime
  bounds
- `tests/tPtr.nim`: array literals produce slices and `.data` is a pointer
- `tests/tLifetime.nim`: slice escapes through returns and stores

## Related

- [Array literals](arrays.md#KOVY-ARRAYS)
- [Pointers](pointers.md#KOVY-POINTERS)
- [Types](types.md#KOVY-TYPES)
- [Runtime](../internals/runtime.md#INT-RUNTIME-SLICES)
- [Nimgen](../internals/nimgen.md#INT-NIMGEN-SLICES)
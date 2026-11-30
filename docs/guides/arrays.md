# Arrays and slices

<!-- doc-id: KOVY-GUIDE-ARRAYS -->
<!-- status: current -->

<a id="KOVY-GUIDE-ARRAYS"></a>
Kovy has no separate array value type. An array literal allocates contiguous
elements and returns a slice `T[]` that views them. The slice stores a length
and a pointer, so indexing is bounds-checked.

## Literals and inference

<!-- expect-errors: OK -->
```kovy
int[] numbers = [1, 2, 3]
bool[] flags = [true, false]
```

Without `of T`, the element type is inferred from the first element. A number
literal becomes `int`; a boolean literal becomes `bool`; a mutable element is
read as its inner type.

Every remaining element is checked against the inferred type. A mismatch is
`ERR-errDoesNotFit`:

<!-- expect-errors: errDoesNotFit -->
```kovy
int[] bad = [1, true]
```

## Explicit element type

Add `of T` to state the element type independent of the first element.

<!-- expect-errors: OK -->
```kovy
int[] numbers = [1, 2] of int
bool[] flags = [true, false] of bool
```

An empty literal cannot infer anything, so it requires `of T`:

<!-- expect-errors: OK -->
```kovy
int[] empty = [] of int
```

<!-- expect-errors: errArrayTypeRequired -->
```kovy
int[] empty = []
```

The declared variable type does not participate in inference: `int[] p = []`
still fails, because the literal itself has no element to inspect.

## Reading and writing elements

Use `[i]` to index a slice. The index must satisfy `0 <= i < len`; otherwise
the program raises `IndexDefect` at runtime.

<!-- expect-errors: OK -->
```kovy
int[] mut numbers = [10, 20, 30]
numbers[0] = 11
numbers[1] = 21
int first = numbers[0]
int second = numbers[1]
println(numbers.len)
```

The slice symbol must be mutable to write through it. An immutable `int[]`
can read but not assign:

<!-- expect-errors: OK -->
```kovy
int[] numbers = [10, 20, 30]
int first = numbers[0]
```

<!-- expect-errors: errImmutableAssignment -->
```kovy
int[] numbers = [10, 20, 30]
numbers[0] = 11
```

There is no implicit conversion from a slice to a pointer. Use `.data` when
pointer arithmetic or a pointer parameter is required:

<!-- expect-errors: OK -->
```kovy
int[] values = [3, 4, 5]
int* base = values.data
int first = #(base + 0)
int third = #(base + 2)
```

`.data` and `.len` are read-only. They cannot be assigned:

<!-- expect-errors: errImmutableAssignment -->
```kovy
int[] mut values = [1, 2]
values.len = 3
```

## Ranges

A range `s[start..finish]` returns a sub-slice. The start is inclusive and the
finish is exclusive.

<!-- expect-errors: OK -->
```kovy
int[] values = [10, 20, 30, 40]
int[] middle = values[1..3]
println(middle.len)
int first = middle[0]
```

The bounds satisfy `0 <= start <= finish <= len`, otherwise the program raises
`RangeDefect`. An empty range such as `values[1..1]` is valid.

Ranges also work on pointers. A pointer range checks only `start >= 0` and
`finish >= start`, because a pointer carries no length:

<!-- expect-errors: OK -->
```kovy
int* base = alloc 4 of int
int[] view = base[1..4]
```

Writing through a sub-slice is allowed when the original slice is mutable:

<!-- expect-errors: OK -->
```kovy
int[] mut values = [10, 20, 30]
values[1..3][0] = 99
```

Assigning the sub-slice view itself is not supported:

<!-- expect-errors: errSliceAssignment -->
```kovy
int[] mut values = [10, 20, 30]
int[] other = [1, 2]
values[1..3] = other
```

The range is a temporary view of the storage, not a place to store a new
slice. Assign its elements instead. Rebinding a `mut` slice variable is a
different operation and is allowed: `values = other` is accepted because
`values` is declared with `mut`.

## Nested arrays

An array of arrays is a slice of slices.

<!-- expect-errors: OK -->
```kovy
int[][] grid = [[1, 2], [3, 4]]
int first = grid[0][0]
int last = grid[1][1]
```

A row can be viewed separately:

<!-- expect-errors: OK -->
```kovy
int[][] grid = [[1, 2], [3, 4]]
int[] row = grid[0]
int value = row[1]
```

## Arrays of function values

A function type can be an element type.

<!-- expect-errors: OK -->
```kovy
void hello():
  int x = 1

void()[] handlers = [hello]
handlers[0]()
```

## Allocation restriction

An array literal allocates storage, so it is rejected inside a loop body just
like `alloc`:

<!-- expect-errors: errAllocInLoop -->
```kovy
while true:
  int[] p = [1, 2]
  break
```

Build the array before the loop, or inside a function declared in the loop.

## Rejected element types

`void` cannot be stored. Both an explicit `of void` and an inferred `void`
element are rejected:

<!-- expect-errors: errAllocVoid -->
```kovy
void[] p = [] of void
```

See [ERR-errAllocVoid](../errors/errAllocVoid.md#ERR-errAllocVoid) and
[ERR-errArrayTypeRequired](../errors/errArrayTypeRequired.md#ERR-errArrayTypeRequired).

## Current quirks

- An array literal is a slice, not a pointer. Use `.data` to get a pointer.
- Slices are not writable by themselves. Bind the literal to a `mut` slice
  before writing.
- Assigning a range view is `ERR-errSliceAssignment`; assign elements instead.
  A `mut` slice variable can still be rebound to another slice.
- Pointer indexing is rejected. Use `#(p + i)` for pointers and `p[a..b]` for
  pointer ranges.
- A nested literal without `of` infers from the first inner literal.

## Next steps

- [Slice semantics](../language/slices.md#KOVY-SLICES)
- [Array semantics](../language/arrays.md#KOVY-ARRAYS)
- [Pointers and allocation](pointers-alloc.md#KOVY-GUIDE-POINTERS)
- [RPN interpreter](rpn.md#KOVY-GUIDE-RPN)
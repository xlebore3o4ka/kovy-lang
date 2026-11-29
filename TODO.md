# TODO: срезы `T[]`

## Зафиксированные решения

- [x] Новый тип `T[]`; runtime-представление `{len: int; data: ptr T}`.
- [x] Литерал массива возвращает `T[]`, но по-прежнему размещает хранилище
      через `alloca`.
- [x] `alloc` остаётся `T*`; срез из него делается через `p[s..e]`.
- [x] `addr` не меняется: это адрес символа/lvalue, не конверсия среза.
      `addr x` для `int[] mut x` даёт `T[]*`.
- [x] Поля срезов: `x.data: T*` и `x.len: int`. Оба поля read-only:
      `x.data = p` и `x.len = n` запрещены.
- [x] Поле `data` разрешает запись через указатель, если срез writable:
      `#(x.data + 0) = 1`.
- [x] Index-выражение доступно только срезам. Для указателей остаётся
      `#(p + i)`; `p[i]` — ошибка.
- [x] `x[s..e]` работает и для срезов, и для указателей; `e` исключительный.
- [x] Границы среза: `0 <= s <= e <= len`. Для указателя: `s >= 0`, `e >= s`;
      верхней границы нет.
- [x] Ошибки границ: `IndexDefect` и `RangeDefect` из Nim.
- [x] Поля пока поддерживаются только у срезов; при появлении структур
      `Field` расширяется.
- [x] Новые ошибки: `errSubscriptTarget`, `errSubscriptType`,
      `errUnknownField`.

## Типы и синтаксис

- [x] `types.nim`: `typeSlice`, `newSliceType`, `toStr`, `sameType`, `fits`.
- [x] `tokens.nim`: `tkDot`, `tkDotDot`.
- [x] `lexer.nim`: лексинг `.` и `..`.
- [x] `ast.nim`: `nkIndex`, `nkSlice`, `nkField`, конструкторы и `toStr`.
- [x] `parser.nim`: суффикс `T[]` в `parseType`.
- [x] `parser.nim`: postfix `.field`, `[i]`, `[s..e]`.

## Sema

- [x] Литерал массива возвращает `T[]`.
- [x] `Index`: target только `T[]`; индекс `int`; результат — элемент.
- [x] `Slice`: target `T[]` или `T*`; границы `int`; результат `T[]`.
- [x] `Field`: target только `T[]`; `data` → `T*`, `len` → `int`.
- [x] `Field.data.grantsWrite = target.grantsWrite`; поля не присваиваются.
- [x] `Index.grantsWrite = target.grantsWrite`;
      `Slice.grantsWrite = target.grantsWrite`.
- [x] `addr` оставить без special case.
- [x] `fits`: срезы сравниваются точно, без неявных конверсий.
- [x] Ошибки `errSubscriptTarget`, `errSubscriptType`, `errUnknownField`.

## Codegen и runtime

- [x] `syskovy.nim`: `KovySlice[T]`, `kovySlice`.
- [x] `syskovy.nim`: `kovyIndex(KovySlice[T], int)` с `IndexDefect`.
- [x] `syskovy.nim`: `kovySliceRange` для pointer и slice с `RangeDefect`.
- [x] `nimgen.nim`: `KovySlice[T]` в `nimType`.
- [x] `nimgen.nim`: литерал оборачивать в `kovySlice(..., n)`.
- [x] `nimgen.nim`: `Index` → `kovyIndex(target, i)[]`.
- [x] `nimgen.nim`: `Slice` → `kovySliceRange(target, s, e)`.
- [x] `nimgen.nim`: `Field` → `(target).data` / `(target).len`.
- [x] `nimgen.nim`: зарезервировать имена runtime-хелперов.

## Lifetime

- [x] Срез считается reference type.
- [x] `Field.data` наследует provenance target; `Field.len` — скаляр.
- [x] `Index` — `deref(taint(target))` при чтении и `taint(target)` при записи.
- [x] `Slice` наследует provenance target.
- [x] Параметры-срезы и глобальные срезы сидятся как указатели.
- [x] `assignExprCells` обходит `Field`, `Index`, `Slice`.
- [x] Тесты на escape: `.data` локального среза, range локального среза.

## Тесты

- [x] Обновить `tPtr`, `tSema`, `tLayout`, `tLifetime` под `T[]`.
- [x] Новый `tests/tSlice.nim`: типы, sema, nimgen, runtime.
- [x] Runtime: `IndexDefect`, `RangeDefect`, пустые диапазоны.
- [x] Runtime: запись через `#(x.data + i)`, `.len`, nested slices.
- [x] Проверить сборку сгенерированного Nim.

## Документация

- [x] Новая страница `docs/language/slices.md`.
- [x] Обновить `arrays.md`, `types.md`, `expressions.md`, `grammar.md`,
      `lexical.md`, `mutability.md`, `pointers.md`, `overview.md`,
      `pipeline.md`, `control-flow.md`, `indentation.md`.
- [x] Обновить `docs/guides/arrays.md`.
- [x] Обновить internals: `types.md`, `ast.md`, `nimgen.md`, `runtime.md`,
      `lifetime.md`.
- [x] Новые error-страницы и строки в трёх индексах ошибок.
- [x] Обновить `docs/_meta/coverage.md`.
- [x] Обновить reference: tokens, operators, precedence, syntax-index.

## Миграция

- [x] CI smoke: `int* xs = [...]` → `int[] xs = [...]`.
- [x] `examples/ticTacToe.kovy`: `int**` → `int[][]`, `int*` → `int[]`.
- [x] Проверить `nimble test` и docs-чекер.
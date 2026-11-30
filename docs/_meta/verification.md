# Verification protocol

<a id="KOVY-VERIFICATION"></a>
Documentation is verified against the working tree, not against memory.

## Required checks

1. **Error inventory.** Every `ErrorKind` in `src/errors.nim` has one page in
   `docs/errors/`, one row in `docs/errors/index.md`, and one row in
   `docs/_meta/coverage.md`.
2. **Locale inventory.** Every error page names the matching key in
   `src/error_locales/en.json`, and its placeholder table matches the message
   and addinfo.
3. **Emitter inventory.** Every `newError` call in `src/parser/lexer.nim`,
   `src/parser/parser.nim`, `src/visitors/sema.nim`,
   `src/visitors/lifetime.nim`, and `src/visitors/nimgen.nim` is represented by
   at least one `TRG-*` section.
4. **Syntax inventory.** Every `TokenKind`, parser production, and AST
   `NodeKind` appears in `_meta/coverage.md`.
5. **Type inventory.** Every `TypeKind` appears in `_meta/coverage.md`.
6. **Reference integrity.** All internal links resolve to an existing file and
   anchor; no anchor is duplicated.
7. **Executable examples.** Snippets marked `expect-errors` are run through
   lexer, parser, sema, `finalize`, lifetime analysis, and nimgen; the exact
   error sequence must match.
8. **Regression suite.** `nimble test --hints:off --warnings:off` passes.
9. **Example program.** `examples/rpn.kovy` is analysed with the same pipeline.

## Checker

The repository-local checker is `scripts/check_docs.nim` (built with the
project's `src/` on the path). It performs checks 1-7 and check 9, and prints
every mismatch with a file and line. Run it from the repository root:

```sh
nim c --path:src --hints:off --warnings:off -o:/tmp/check_docs scripts/check_docs.nim
/tmp/check_docs
```

The checker is intentionally independent of any Markdown renderer.

## Continuous integration

`.github/workflows/ci.yml` runs on pushes and pull requests to `master`:

- **Test suite** installs the Nimble dependencies and runs
  `nimble test --hints:off --warnings:off`.
- **Documentation check** builds `scripts/check_docs.nim` and runs it from the
  repository root.

Both jobs use Nim 2.2.12. A documentation failure fails the CI run.

## Manual audit

Automated checks cannot decide whether prose is complete. Before a docs
release, run:

```sh
grep -RIn "newError" src/parser src/visitors
grep -RIn "err[A-Z]" src/error_locales/en.json
grep -RIn "test \"" tests
```

Map each hit to a `TRG-*`, a semantic rule, or a deliberately internal
mechanism. Record the audit date and base commit here.

## Verification record

| Date | Base commit | Result |
|---|---|---|
| 2026-11-27 | `9300df6` plus working tree | Documentation created. Checker passed 83 Markdown pages, 253 executable snippets, 40 error kinds, and 719 internal links; `nimble test --hints:off --warnings:off` passed. |
| 2026-11-27 | `93d4cd1` plus working tree | Added the detailed `errSyntax` separator message and the `errIllformedArgument` parser emitter. Checker passed 83 Markdown pages, 255 executable snippets, 40 error kinds, and 725 internal links; `nimble test --hints:off --warnings:off` passed. |
| 2026-11-28 | `aa8f0af` plus working tree | Added the `kovy` CLI skeleton and `check` in human mode: argument parsing, file/stdin input, `--locale`/`--locale-path`, `--no-nimgen`, help/version, and exit codes. Checker passed 84 Markdown pages, 255 executable snippets, 40 error kinds, and 734 internal links; `nimble test --hints:off --warnings:off` passed including `tests/tCli.nim`. |
| 2026-11-28 | `aa8f0af` plus working tree | Added `--json` for `check` with `schemaVersion: 1` reports, public `formatMessage`/`formatAddinfo`, per-stage `phase` labels, JSON escaping tests, and a compile-time package version from Nimble. Checker passed 84 Markdown pages, 255 executable snippets, 40 error kinds, and 734 internal links; `nimble test --hints:off --warnings:off` passed. |
| 2026-11-28 | `aa8f0af` plus working tree | Added `kovy emit`, a compile-time embedded `syskovy.nim`, adjacent runtime output, `-o -`, emit tests, and a generated-Nim compile check. Checker passed 84 Markdown pages, 255 executable snippets, 40 error kinds, and 734 internal links; `nimble test --hints:off --warnings:off` passed. |
| 2026-11-28 | `aa8f0af` plus working tree | Added `kovy build`: temporary-directory compilation through `std/osproc`, curated targets with raw `--os`/`--cpu`/`--cc` overrides, `--release`/`--debug`/`--nim`/`--nimcache`, `--keep-nim`, and a build-and-run integration test. Checker passed 84 Markdown pages, 255 executable snippets, 40 error kinds, and 734 internal links; `nimble test --hints:off --warnings:off` passed with 59 CLI tests. |
| 2026-11-28 | `f26de1b` plus working tree | Added `kovy run`, which compiles and immediately executes the binary, propagates its exit code, and supports `--clean` to remove the binary afterward. Added run argument/cleanup tests and a run smoke step. Checker passed 84 Markdown pages, 255 executable snippets, 40 error kinds, and 734 internal links; `nimble test --hints:off --warnings:off` passed with 68 CLI tests. |
| 2026-11-28 | `f26de1b` plus working tree | Added `--` line comments ending at newline or EOF, with no block comments. Comment-only lines are transparent to indentation and do not mix tab/space detection; added `tests/tComments.nim` and lexical/indentation docs. Checker passed 84 Markdown pages, 255 executable snippets, 40 error kinds, and 735 internal links; `nimble test --hints:off --warnings:off` passed. |
| 2026-11-28 | `0fc9a08` plus working tree | Added `%` as a binary integer remainder operator at multiplicative precedence, lexed as `tkPercent` and emitted as Nim `mod`. Added `tests/tOperators.nim` and updated token, operator, precedence, grammar, lexical, expression, and coverage docs. Checker passed 84 Markdown pages, 255 executable snippets, 40 error kinds, and 735 internal links; `nimble test --hints:off --warnings:off` passed with 10 operator tests. |
| 2026-11-28 | `170d9cc` plus working tree | Added layout-free groups: inside `(...)` and `[...]` the lexer treats newlines and leading whitespace as trivia and emits no `EOS`/`INDENT`/`DEDENT`, leaving the block indentation stack untouched. Multi-line arrays, calls, parameters, and grouped expressions now parse without parser-side ignore helpers. Added `tests/tLayout.nim` and updated indentation, lexical, grammar, array, and expression docs. Checker passed 84 Markdown pages, 255 executable snippets, 40 error kinds, and 736 internal links; `nimble test --hints:off --warnings:off` passed with 12 layout tests. |
| 2026-11-29 | `f825259` plus working tree | Added the declarative built-in registry in `src/builtins.nim` with `println(int)`, `println(bool)`, and `assert(bool)`, sema registration as global overloads, `kovyRuntime.*` lowering, neutral lifetime summaries, first-class built-in values, and runtime implementations. Added `tests/tBuiltins.nim` including an `assert(false)` subprocess check, plus the built-in reference page and registry coverage in the docs checker. Checker passed 89 Markdown pages, 281 executable snippets, 44 error kinds, and 794 internal links; `nimble test --hints:off --warnings:off` passed. |
| 2026-11-30 | `30d9c96` plus working tree | Implemented slices `T[]`: slice-only indexing, slice and pointer ranges, read-only `data`/`len` fields, array literals producing `T[]`, bounds-checked runtime helpers, slice lifetime provenance, and `errSubscriptTarget`/`errSubscriptType`/`errUnknownField`. Migrated array-literal examples, the CI smoke test, and `examples/ticTacToe.kovy` to slices. Added `tests/tSlice.nim`, `docs/language/slices.md`, three error pages, and `docs/internals/lifetime.md`; updated all indexes, references, and guides. Checker passed 94 Markdown pages, 308 executable snippets, 47 error kinds, and 866 internal links; `nimble test --hints:off --warnings:off` passed all suites, and the tic-tac-toe example and CI smoke program compiled and ran. |
| 2026-11-30 | `34afc50` plus working tree | Added `errSliceAssignment` for assigning a whole range view (`s[a..b] = t` and `p[a..b] = t`), while `errImmutableAssignment` remains for fields and other immutable lvalues. Added the range and pointer-range rejection tests, the new error page, all three index rows, and updated slice, array, expression, mutability, sema-internals, and test-map docs. Checker passed 95 Markdown pages, 311 executable snippets, 48 error kinds, and 879 internal links; `nimble test --hints:off --warnings:off` passed all suites. |
| 2026-11-30 | `8605ab7` plus working tree | Documented `type` declarations (`type X = T`, `type X as T`, `type X:`) and `expr as T` casts as parser/type-model features. Added the nominal, alias, and struct forms plus their registration, visibility, duplicate diagnostics, and separate type-name namespace; documented cast precedence and the sema `ValueError("not implemented")`. Updated grammar, types, expressions, statements, declarations, overview, AST/type internals, operators, precedence, type compatibility, tokens, keywords, lexical, error, test-map, coverage, and index pages. Checker passed 95 Markdown pages, 313 executable snippets, 48 error kinds, and 917 internal links; `nimble test --hints:off --warnings:off` passed all suites. |
| 2026-11-30 | `d3be055` plus working tree | Implemented the type-declaration and cast model in sema and nimgen: nominal `=` identity with no inherited fields or operations, literal `as` aliases, `:` structs with read/write fields, constant field defaults, safe `as` casts, and recursive pointer/slice/function fields. Added `errInvalidCast`, `errIllformedField`, `errNotCompileTimeValue`, and `errRecursiveType`, placeholder resolution for self-references, and type/value collision checks. Nimgen emits struct objects, aliases, `ptr Self` fields, field-default constructors, and `cast[Target]` with identity elision. Renamed `src/type_tracker.nim` to `src/typeTracker.nim`. Added `tests/tNimgen.nim` and updated types, expressions, grammar, declarations, overview, slices, operators, type compatibility, AST/type/sema/nimgen internals, test map, coverage, semantics index, and four error pages. Checker passed 99 Markdown pages, 341 executable snippets, 52 error kinds, and 972 internal links; `nimble test --hints:off --warnings:off` passed all suites, and the rebuilt CLI checked and emitted a recursive struct program. |
| 2026-11-30 | `d3be055` plus working tree | Restricted type declarations to global scope. `Sema.visit(TypeDecl)` now reports `errTypeOutsideGlobal` in a function body, branch, or loop before registering the type, while nimgen emits each valid declaration at its statement position (the hoisting experiment was reverted). Added the error page, index and coverage rows, a three-case sema test, and removed the block-local nimgen tests. Updated types, statements, declarations, grammar, scopes, sema/nimgen internals, and test-map docs. Checker passed 100 Markdown pages, 346 executable snippets, 53 error kinds, and 982 internal links; `nimble test --hints:off --warnings:off` passed all suites. |
| 2026-12-01 | `afd3228` plus working tree | Changed human-readable diagnostic locations from `(column,line)` to `(line,column)` in `formatError`, so the printed form now matches the JSON field order. Updated the error-system and CLI reference docs, the Sublime diagnostic header and its docs, corrected the formatting example, and added a sema regression test. Checker passed 100 Markdown pages, 346 executable snippets, 53 error kinds, and 982 internal links; `nimble test --hints:off --warnings:off` passed all suites. |

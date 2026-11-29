# Kovy for Sublime Text

This package provides Kovy syntax highlighting, the docs-matching color
schemes, smart indentation, a separate diagnostic details tab, and a shortcut
to the online error reference. Diagnostics
are delivered by the [LSP package](https://lsp.sublimetext.io/) through the Kovy
language server in `editors/lsp/kovy_lsp.py`, so error squiggles, gutter marks,
hover text, and diagnostic navigation all use the same language-server session.

## Install

1. Install **LSP** from Package Control (`Ctrl+Shift+P` → **Package Control:
   Install Package** → `LSP`). The Kovy diagnostics require LSP; syntax
   highlighting, smart Enter, and the color schemes work without it.
2. Copy or symlink this directory into Sublime Text's `Packages` directory and
   name it `Kovy`.

From the repository root on Linux:

```bash
ln -s "$PWD/editors/sublime/Kovy" "$HOME/.config/sublime-text/Packages/Kovy"
```

macOS:

```bash
ln -s "$PWD/editors/sublime/Kovy" \
  "$HOME/Library/Application Support/Sublime Text/Packages/Kovy"
```

Windows (PowerShell, run as the current user):

```powershell
New-Item -ItemType SymbolicLink `
  -Path "$env:APPDATA\Sublime Text\Packages\Kovy" `
  -Target (Resolve-Path "editors\sublime\Kovy")
```

Alternatively, copy the directory.  Restart Sublime Text after installing or
updating the package.

The package expects the repository checkout layout: the language server is
loaded from `editors/lsp/kovy_lsp.py`, two directories above
`editors/sublime/Kovy`.  If you keep the server elsewhere, set
`kovy_lsp_server` to its absolute path.

### Migrating from `Packages/User/Kovy.sublime-syntax`

Earlier development copies lived in `Packages/User`.  If you installed one,
remove the old files and select **Kovy** again from **View → Syntax** for open
Kovy files.  A saved session that still points at
`Packages/User/Kovy.sublime-syntax` fails at startup with:

```text
Error loading syntax file "Packages/User/Kovy.sublime-syntax": Unable to stat ...
```

Either pick the new syntax once per open view, or close Sublime Text and replace
that path with `Packages/Kovy/Kovy.sublime-syntax` in the session files under
`Local/` before reopening.  Do not keep both copies around: they show up as two
identical `Kovy` entries in the syntax menu.

## How diagnostics work

`Kovy.sublime-settings` is both the syntax settings file for `source.kovy` and
the LSP server configuration.  You do not need a separate entry in
`Packages/User/LSP.sublime-settings`.

The server runs:

```text
python3 editors/lsp/kovy_lsp.py --stdio
```

and asks the compiler for diagnostics with:

```text
kovy check --json - --name <document path>
```

The compiler remains the single source of truth.  The server does not parse
Kovy independently.

### Finding `kovy`

The language server resolves the compiler in this order:

1. `kovyPath` in `initialization_options` (set from `kovy_executable` in
   `Kovy.sublime-settings` when non-empty);
2. the `KOVY_BIN` environment variable;
3. `kovy` on `PATH`;
4. a `bin/kovy` (or `bin/kovy.exe`) found by walking up from the current file
   and the open workspace folders.

For a source checkout, the fourth rule finds `./bin/kovy` automatically.  Set
`kovy_executable` only when the compiler is installed somewhere unusual:

```json
{
  "kovy_executable": "/home/me/kovy-lang/bin/kovy"
}
```

## Commands and keys

| Command Palette entry | Key | Action |
|---|---|---|
| `Kovy: Show Diagnostic Details` | `Ctrl+Alt+K` (`Cmd+Alt+K`) | Open/focus the details tab; press again inside the tab to close it |
| `Kovy: Open Error Documentation` | `Ctrl+Alt+G` (`Cmd+Alt+G`) | Open the online error reference page for the diagnostic under the caret |
| `Kovy: Next Diagnostic` | `F4` | Jump to the next error |
| `Kovy: Previous Diagnostic` | `Shift+F4` | Jump to the previous error |
| `Kovy: Restart Language Server` | | Restart the Kovy server |

`Kovy: Open Error Documentation` maps the diagnostic kind to its page in the
online error reference, for example `errArrayTypeRequired` opens
`errors/errArrayTypeRequired.html`.  If there is no diagnostic under the
caret, it reports that instead of opening a page.  The shortcut also works
while the details tab is focused.  Set `kovy_docs_url` to point at a local or
forked documentation site.

The details tab shows the diagnostic under the caret using the compiler's
own layout:

```text
/home/me/game.kovy(13,2) [errUnknownSymbol] sema
  |
  | int value = conter
  V             ~~~~~~
Unknown symbol: 'conter'
  Perhaps you meant 'counter'?
Docs: Ctrl+Alt+G opens the error reference.
```

It includes the kind, phase, file, column, line, source line, message, and
`addinfo`.  The `(column,line)` location and the `|` / `V` layout match the
`kovy check` output.  The tab is a normal read-only scratch view, created the
same way as a Terminus view: it has its own tab, can be moved to another group,
and can be closed like any other tab.  In `"manual"` mode it stays open and
keeps updating as the caret moves; `"auto"` opens it when the caret enters a
diagnostic and keeps it open.

When the details tab is narrower than 80 columns, the header switches to a
shorter two-line form with the immediate folder and file name:

```text
kovy-test/game.kovy(13,2)
[errUnknownSymbol] sema
  |
  | int value = conter
  |             ~~~~~~
Unknown symbol: 'conter'
  Perhaps you meant 'counter'?
Docs: Ctrl+Alt+G opens the error reference.
```

The width is measured again when the tab is focused and while it is visible, so
the layout follows a split resize without reopening the tab.

The source line itself is highlighted with the Kovy scopes, so types,
pointers, names, calls, operators, and comments keep their normal colors.  Only
the `|` gutter and the `^` / `~` marker use the diagnostics style.

### Smart Enter

`Enter` after a block-opening `:` inserts a newline and adds exactly one
indentation level.  Other lines keep their current indentation.  Set
`kovy_smart_enter` to `false` to use Sublime's normal Enter behaviour.

### Comments

Kovy uses `--` for line comments; there are no block comments.  A comment runs
to the end of the line and may follow code:

```kovy
-- a whole-line comment
int x = 1 -- a trailing comment
```

`Ctrl+/` (`Cmd+/` on macOS) toggles line comments.  `Ctrl+Shift+/`
(`Cmd+Shift+/`) shows a reminder that Kovy has no block comments.  `#` remains
the dereference operator, not a comment marker.

## Settings

`Kovy.sublime-settings` is applied automatically to `source.kovy`.  It also
contains the syntax-specific editor settings (two spaces, no wrapping) and the
default dark color scheme.

### Package settings

| Setting | Default | Meaning |
|---|---|---|
| `kovy_python` | `""` | Python interpreter for the language server; empty auto-detects `python3` or `python` |
| `kovy_lsp_server` | `""` | Path to `kovy_lsp.py`; empty uses `editors/lsp/kovy_lsp.py` in this checkout |
| `kovy_executable` | `""` | Compiler path; empty lets the server auto-detect `bin/kovy` |
| `kovy_details_mode` | `"manual"` | `"manual"` (open with the shortcut), `"auto"` (open when the caret enters a diagnostic and keep the tab open), or `"off"` |
| `kovy_docs_url` | `"https://xlebore3o4ka.github.io/kovy-lang"` | Base URL of the online documentation used by `Kovy: Open Error Documentation`; change it for a local build or a fork |
| `kovy_smart_enter` | `true` | Add one indentation level after a block-opening `:` |

### Language-server settings

These are passed to the language server under `initialization_options` and
`settings.kovy`.

| Setting | Default | Meaning |
|---|---|---|
| `kovyPath` | `""` | Compiler path; empty means auto-detect |
| `noNimgen` | `false` | Pass `--no-nimgen` (faster, skips `errNonConcreteType`) |
| `locale` | `""` | Pass `--locale <name>` |
| `localePath` | `""` | Pass `--locale-path <path>` |
| `extraArgs` | `[]` | Extra arguments inserted before `--name` |
| `debounceMs` | `300` | Delay before checking after a change |
| `timeoutMs` | `20000` | Per-check process timeout |
| `checkOnOpen` | `true` | Check when a document opens |
| `checkOnChange` | `true` | Check after changes |
| `checkOnSave` | `true` | Check after saves |

Example:

```json
{
  "kovy_executable": "/home/me/kovy-lang/bin/kovy",
  "kovy_details_mode": "auto",
  "initialization_options": {
    "noNimgen": true,
    "debounceMs": 600
  }
}
```

`noNimgen` is useful for very fast feedback, but it skips the `nimgen` phase and
therefore does not report `errNonConcreteType`.

## Color schemes

- `Kovy.sublime-color-scheme` — dark scheme matching the documentation.
- `Kovy Light.sublime-color-scheme` — light scheme matching the docs light theme.

The dark scheme is selected by `Kovy.sublime-settings`.  Switch to the light
one with **UI: Select Color Scheme** or by setting `color_scheme` to
`Packages/Kovy/Kovy Light.sublime-color-scheme`.

## Limitations

Diagnostics, hover text, and next/previous diagnostic navigation are available.
Go-to-definition, completion, and rename still belong to future language-server
work; the compiler only exposes diagnostics today.

Diagnostics are computed for the current buffer only.  Kovy files are compiled
independently, and `kovy check` takes stdin, so the server never writes a
temporary file or changes the document on disk.
"""Kovy support for Sublime Text.

Diagnostics, hover text, and diagnostic navigation come from the LSP package
and the Kovy language server in ``editors/lsp/kovy_lsp.py``.  This module also
adds the small editor conveniences that are not part of LSP:

* a separate scratch view with the details of the diagnostic under the caret,
  which uses a shorter layout when the tab is narrower than 80 columns;
* a shortcut that opens the online error reference page for the diagnostic
  under the caret;
* smart Enter, which adds one indentation level after a block-opening ``:``;
* a guard for the block-comment shortcut, because Kovy only has ``--`` line
  comments.

The details view is a normal tab, created the same way as a Terminus view.  It
is not an output panel: it can be moved to another group, compared side by
side with the source, or closed like any other tab.  The syntax highlighting
and the color schemes remain useful without LSP; the details view and the LSP
keybindings simply do nothing until a language server session is attached.
"""

import os
import re
import shutil
import webbrowser

import sublime
import sublime_plugin


DETAIL_SYNTAX = "Packages/Kovy/Kovy Diagnostics.sublime-syntax"
SETTINGS_FILE = "Kovy.sublime-settings"
DOCS_BASE_URL = "https://xlebore3o4ka.github.io/kovy-lang"

# view id -> list of (LSP Diagnostic, sublime.Region)
_DIAGNOSTICS = {}

# window id -> details view id / source view id
_DETAIL_VIEWS = {}
_DETAIL_SOURCES = {}
_DETAIL_NARROW = {}

# The details view is re-rendered when its width crosses the narrow threshold.
_WIDTH_TIMER_ACTIVE = False
_WIDTH_TIMER_MS = 750
_NARROW_COLUMNS = 80
_PLUGIN_ACTIVE = True

_LSP_PLUGIN_CLASS = None
_LSP_IMPORT_ATTEMPTS = 0


# ---------------------------------------------------------------------------
# Small helpers


def _setting(view, key, default=None):
    value = view.settings().get(key)
    return default if value is None else value


def _is_kovy(view):
    return bool(view) and view.match_selector(0, "source.kovy")


def _details_mode(view):
    settings = view.settings()
    mode = settings.get("kovy_details_mode")
    if mode is None:
        # Backwards compatibility with the first panel-based version.
        mode = settings.get("kovy_details_panel")
    mode = str(mode if mode is not None else "manual").strip().lower()
    if mode not in ("auto", "manual", "off"):
        return "manual"
    return mode


def _indent_unit(view):
    tab_size = _setting(view, "tab_size", 2)
    try:
        tab_size = max(1, int(tab_size))
    except (TypeError, ValueError):
        tab_size = 2
    if _setting(view, "translate_tabs_to_spaces", True):
        return " " * tab_size
    return "\t"


def _clamped_int(value, default=0, minimum=0):
    try:
        return max(minimum, int(value))
    except (TypeError, ValueError):
        return default


def _markup_text(value):
    if isinstance(value, dict):
        return str(value.get("value") or "")
    return "" if value is None else str(value)


def _diagnostic_data(diagnostic):
    data = diagnostic.get("data") if isinstance(diagnostic, dict) else None
    return data if isinstance(data, dict) else {}


def _diagnostic_message(diagnostic):
    data = _diagnostic_data(diagnostic)
    if data.get("message"):
        return _markup_text(data.get("message"))
    return _markup_text(diagnostic.get("message"))


def _diagnostic_addinfo(diagnostic):
    data = _diagnostic_data(diagnostic)
    value = data.get("addinfo")
    return _markup_text(value).strip()


def _diagnostic_under_point(view, point):
    entries = _DIAGNOSTICS.get(view.id()) or []
    selected = []
    for diagnostic, region in entries:
        if region.begin() <= point <= region.end():
            selected.append(diagnostic)
    return selected


def _diagnostics_under_caret(view):
    selection = view.sel()
    point = selection[0].b if selection else 0
    return _diagnostic_under_point(view, point)


def _diagnostic_kind(diagnostic):
    data = _diagnostic_data(diagnostic)
    kind = data.get("kind") or diagnostic.get("code") or ""
    return str(kind).strip()


def _docs_base_url(view):
    value = _setting(view, "kovy_docs_url", DOCS_BASE_URL)
    value = str(value or DOCS_BASE_URL).strip() or DOCS_BASE_URL
    return value.rstrip("/")


def _error_docs_url(view, kind):
    """Return the online reference page for ``kind``.

    Every declared ErrorKind has a page at ``errors/<kind>.html`` in the docs
    site.  Unknown or missing kinds fall back to the error catalogue, so the
    shortcut always opens something useful.
    """
    base = _docs_base_url(view)
    if re.match(r"^err[A-Za-z0-9_]+$", kind or ""):
        return "%s/errors/%s.html#ERR-%s" % (base, kind, kind)
    return "%s/errors/index.html" % base


def _open_external_url(url):
    try:
        sublime.run_command("open_url", {"url": url})
    except Exception:
        webbrowser.open(url, new=2)


def _format_diagnostic(view, diagnostic, narrow=False):
    data = _diagnostic_data(diagnostic)
    path = view.file_name() or "buffer.kovy"
    line = _clamped_int(data.get("line"), 0)
    column = _clamped_int(data.get("column"), 0)
    length = _clamped_int(data.get("length"), 0)
    kind = data.get("kind") or diagnostic.get("code") or "error"
    phase = data.get("phase") or ""
    message = _diagnostic_message(diagnostic)
    addinfo = _diagnostic_addinfo(diagnostic)

    source_line = data.get("sourceLine")
    if source_line is None and line > 0:
        point = view.text_point(line - 1, 0)
        source_line = view.substr(view.line(point))
    source_line = "" if source_line is None else str(source_line)

    marker = "^" if length < 2 else "~"
    marker = marker * max(1, length)
    if narrow:
        header = "%s(%d,%d)" % (_short_path(view), line, column)
        context = "[%s]" % kind
        if phase:
            context += " " + phase
        lines = [header, context, "  |", "  | " + source_line]
        lines.append("  | " + " " * max(0, column - 1) + marker)
    else:
        header = "%s(%d,%d) [%s]" % (path, line, column, kind)
        if phase:
            header += " " + phase
        lines = [header, "  |", "  | " + source_line]
        lines.append("  V " + " " * max(0, column - 1) + marker)
    lines.append(message)
    if addinfo:
        # Indent the block once, like the terminal reporter, so the addinfo's
        # own continuation indentation stays relative instead of being
        # doubled line by line.
        lines.extend(("  " + addinfo).splitlines())
    return "\n".join(lines)


def _short_path(view):
    name = view.file_name()
    if not name:
        return "buffer.kovy"
    base = os.path.basename(name)
    parent = os.path.basename(os.path.dirname(name))
    if parent:
        return parent + "/" + base
    return base


def _docs_shortcut():
    return "Cmd+Alt+G" if sublime.platform() == "osx" else "Ctrl+Alt+G"


def _docs_hint():
    return "Docs: %s opens the error reference." % _docs_shortcut()


def _format_diagnostics(view, diagnostics, narrow=False):
    hint = _docs_hint()
    if not diagnostics:
        return (
            "No Kovy diagnostic under the caret.\n"
            "\n"
            "Move the caret over an error to see its details.\n"
            "F4 / Shift+F4 jump to the next / previous diagnostic.\n"
            + hint
            + "\n"
        )
    return "\n\n".join(
        _format_diagnostic(view, d, narrow) for d in diagnostics
    ) + "\n\n" + hint


# ---------------------------------------------------------------------------
# Details view plumbing


def _detail_view(window):
    view_id = _DETAIL_VIEWS.get(window.id())
    if view_id is None:
        return None
    view = sublime.View(view_id)
    if not view.is_valid() or view.window() != window:
        _DETAIL_VIEWS.pop(window.id(), None)
        _DETAIL_SOURCES.pop(window.id(), None)
        _DETAIL_NARROW.pop(window.id(), None)
        return None
    return view


def _detail_title(source_view):
    name = source_view.file_name()
    if name:
        name = os.path.basename(name)
    else:
        name = source_view.name() or "buffer.kovy"
    return "Kovy Diagnostics: " + name


def _detail_columns(view):
    """Return the visible width of ``view`` in character cells, or 0."""
    if view is None or not view.is_valid():
        return 0
    try:
        width, _ = view.viewport_extent()
        em = view.em_width()
    except Exception:
        return 0
    if not width or not em or em <= 0:
        return 0
    return int(width / em)


def _is_narrow(view):
    columns = _detail_columns(view)
    return 0 < columns < _NARROW_COLUMNS


def _create_details(window, source_view):
    group, _ = window.get_view_index(source_view)
    detail = window.new_file()
    detail.set_scratch(True)
    detail.assign_syntax(DETAIL_SYNTAX)
    settings = detail.settings()
    settings.set("kovy_diagnostics_view", True)
    settings.set("gutter", False)
    settings.set("line_numbers", False)
    settings.set("word_wrap", False)
    settings.set("draw_white_space", "none")
    settings.set("scroll_past_end", False)
    settings.set("highlight_line", False)
    settings.set("auto_complete", False)
    settings.set("spell_check", False)
    detail.set_name(_detail_title(source_view))
    _DETAIL_VIEWS[window.id()] = detail.id()
    _DETAIL_SOURCES[window.id()] = source_view.id()
    if group >= 0:
        # Keep the diagnostics tab next to the source, even when the source is
        # in a non-active group.
        try:
            window.set_view_index(
                detail, group, len(window.views_in_group(group))
            )
        except Exception:
            pass
    return detail


def _write_details(detail, text):
    detail.set_read_only(False)
    detail.run_command("kovy_detail_replace", {"text": text})
    detail.set_read_only(True)


def _render_details(window, source_view, detail, narrow=None):
    """Refresh ``detail`` from the diagnostic under the source caret.

    ``narrow`` is passed explicitly when the width has just been measured, so
    the layout decision and the rendered text cannot disagree.
    """
    diagnostics = _diagnostics_under_caret(source_view)
    if narrow is None:
        narrow = _is_narrow(detail)
    text = _format_diagnostics(source_view, diagnostics, narrow)
    _DETAIL_SOURCES[window.id()] = source_view.id()
    _DETAIL_NARROW[window.id()] = bool(narrow)
    detail.set_name(_detail_title(source_view))
    _write_details(detail, text)
    return narrow


def _close_details(window, source_view=None):
    detail = _detail_view(window)
    if detail is not None:
        detail.close()
    _DETAIL_VIEWS.pop(window.id(), None)
    _DETAIL_SOURCES.pop(window.id(), None)
    _DETAIL_NARROW.pop(window.id(), None)
    if (
        source_view is not None
        and source_view.is_valid()
        and source_view.window() == window
    ):
        window.focus_view(source_view)


def _update_details_for_view(view, force_show=False):
    if not view.is_valid() or not _is_kovy(view):
        return
    window = view.window()
    if window is None:
        return

    mode = _details_mode(view)
    if not force_show and mode == "off":
        return

    detail = _detail_view(window)
    previous = window.active_view()
    created = False
    if detail is None:
        selection = view.sel()
        point = selection[0].b if selection else 0
        diagnostics = _diagnostic_under_point(view, point)
        if force_show or (mode == "auto" and diagnostics):
            detail = _create_details(window, view)
            created = True
            _start_width_watch()
        else:
            return

    _render_details(window, view, detail)

    if force_show:
        window.focus_view(detail)
        # The viewport size is reliable only after the tab has been laid out.
        _render_details(window, view, detail)
    elif created:
        # A new tab steals focus.  Return to wherever the user was before.
        if previous is not None and previous.is_valid():
            window.focus_view(previous)
        else:
            window.focus_view(view)


def _start_width_watch():
    global _WIDTH_TIMER_ACTIVE
    if _WIDTH_TIMER_ACTIVE or not _PLUGIN_ACTIVE:
        return
    _WIDTH_TIMER_ACTIVE = True
    sublime.set_timeout(_watch_widths, _WIDTH_TIMER_MS)


def _watch_widths():
    """Re-render details tabs when their width crosses the narrow threshold."""
    global _WIDTH_TIMER_ACTIVE
    _WIDTH_TIMER_ACTIVE = False
    if not _PLUGIN_ACTIVE:
        return

    alive = False
    seen = set()
    for window in sublime.windows():
        window_id = window.id()
        if window_id not in _DETAIL_VIEWS:
            continue
        seen.add(window_id)
        detail = _detail_view(window)
        if detail is None:
            _DETAIL_NARROW.pop(window_id, None)
            continue
        alive = True
        narrow = _is_narrow(detail)
        if _DETAIL_NARROW.get(window_id) == narrow:
            continue
        source_id = _DETAIL_SOURCES.get(window_id)
        source = sublime.View(source_id) if source_id is not None else None
        if (
            source is not None
            and source.is_valid()
            and source.window() == window
        ):
            _render_details(window, source, detail, narrow)
        else:
            # Keep the view usable even if its source view is gone.
            _DETAIL_NARROW[window_id] = narrow

    # Forget tabs whose window has been closed without an on_close event.
    for window_id in list(_DETAIL_VIEWS):
        if window_id not in seen:
            _DETAIL_VIEWS.pop(window_id, None)
            _DETAIL_SOURCES.pop(window_id, None)
            _DETAIL_NARROW.pop(window_id, None)

    if alive:
        _start_width_watch()


def _store_diagnostics(view, session_buffer):
    entries = list(session_buffer.diagnostics)
    _DIAGNOSTICS[view.id()] = entries
    sublime.set_timeout(lambda: _update_details_for_view(view), 0)


class KovyDetailReplaceCommand(sublime_plugin.TextCommand):
    def run(self, edit, text=""):
        self.view.replace(edit, sublime.Region(0, self.view.size()), text)


# ---------------------------------------------------------------------------
# Commands


class KovyShowDetailsCommand(sublime_plugin.TextCommand):
    """Open, focus, or close the Kovy diagnostics tab."""

    def run(self, edit):
        window = self.view.window()
        if window is None:
            return

        detail = _detail_view(window)
        if detail is not None and detail.id() == self.view.id():
            source_id = _DETAIL_SOURCES.get(window.id())
            source = sublime.View(source_id) if source_id is not None else None
            if source is not None and not source.is_valid():
                source = None
            _close_details(window, source)
            return

        if not _is_kovy(self.view):
            sublime.status_message("Kovy: the active view is not Kovy source")
            return

        if detail is not None:
            window.focus_view(detail)
            return

        _update_details_for_view(self.view, force_show=True)


class KovyOpenErrorDocsCommand(sublime_plugin.TextCommand):
    """Open the reference page for the diagnostic under the caret."""

    def run(self, edit):
        window = self.view.window()
        if window is None:
            return

        view = self.view
        if view.settings().get("kovy_diagnostics_view"):
            # The caret is in the read-only diagnostics tab, which mirrors the
            # diagnostic at the source view's caret.  Use that source view so
            # the shortcut works from either tab.
            source_id = _DETAIL_SOURCES.get(window.id())
            source = (
                sublime.View(source_id) if source_id is not None else None
            )
            if source is None or not source.is_valid():
                sublime.status_message(
                    "Kovy: the source view for this diagnostics tab is gone"
                )
                return
            view = source

        diagnostics = _diagnostics_under_caret(view)
        if not diagnostics:
            sublime.status_message("Kovy: no diagnostic under the caret")
            return

        kind = _diagnostic_kind(diagnostics[0])
        _open_external_url(_error_docs_url(view, kind))
        if kind:
            sublime.status_message("Kovy: opened the docs for " + kind)
        else:
            sublime.status_message("Kovy: opened the error documentation")


class KovyEnterCommand(sublime_plugin.TextCommand):
    """Insert a newline with Kovy-aware indentation."""

    def run(self, edit):
        if not _setting(self.view, "kovy_smart_enter", True):
            self.view.run_command("insert", {"characters": "\n"})
            return

        view = self.view
        unit = _indent_unit(view)
        selections = list(view.sel())
        view.sel().clear()
        new_points = []

        for selection in reversed(selections):
            line = view.line(selection.begin())
            prefix = view.substr(sublime.Region(line.begin(), selection.begin()))
            line_text = view.substr(line)
            indent = re.match(r"[ \t]*", line_text).group(0)

            # A block opener is the last non-whitespace character before the
            # caret.  A line comment may end in `:`, so ignore the colon when
            # the caret is inside one.
            in_comment = view.match_selector(selection.begin(), "comment.line")
            if not in_comment and prefix.rstrip().endswith(":"):
                indent += unit

            text = "\n" + indent
            view.replace(edit, selection, text)
            new_points.append(selection.begin() + len(text))

        for point in sorted(new_points):
            view.sel().add(sublime.Region(point, point))
        if new_points:
            view.show(min(new_points))


class KovyNoBlockCommentsCommand(sublime_plugin.TextCommand):
    """Explain that Kovy only has ``--`` line comments."""

    def run(self, edit):
        sublime.status_message(
            "Kovy has no block comments. Use '--' for a line comment."
        )


# ---------------------------------------------------------------------------
# LSP integration


def _server_path():
    override = sublime.load_settings(SETTINGS_FILE).get("kovy_lsp_server", "")
    if override:
        return os.path.expanduser(os.path.expandvars(str(override)))
    here = os.path.dirname(os.path.realpath(__file__))
    return os.path.normpath(os.path.join(here, "..", "..", "lsp", "kovy_lsp.py"))


def _python_path():
    override = sublime.load_settings(SETTINGS_FILE).get("kovy_python", "")
    if override:
        return os.path.expanduser(os.path.expandvars(str(override)))
    for candidate in ("python3", "python"):
        found = shutil.which(candidate)
        if found:
            return found
    return ""


def _compiler_path():
    override = sublime.load_settings(SETTINGS_FILE).get("kovy_executable", "")
    if not override:
        return ""
    return os.path.expanduser(os.path.expandvars(str(override)))


def _try_register_lsp():
    global _LSP_PLUGIN_CLASS, _LSP_IMPORT_ATTEMPTS
    if _LSP_PLUGIN_CLASS is not None:
        return
    try:
        from LSP.plugin import LspPlugin
        from LSP.plugin import PluginStartError
    except Exception:
        if _LSP_IMPORT_ATTEMPTS < 20:
            _LSP_IMPORT_ATTEMPTS += 1
            sublime.set_timeout(_try_register_lsp, 500)
        return

    class KovyLspPlugin(LspPlugin):

        @classmethod
        def on_pre_start_async(cls, context):
            python = _python_path()
            server = _server_path()
            if not python:
                raise PluginStartError(
                    "Kovy: Python 3 was not found. Set \"kovy_python\" in "
                    "Packages/Kovy/Kovy.sublime-settings."
                )
            if not os.path.isfile(server):
                raise PluginStartError(
                    "Kovy: kovy_lsp.py was not found at %s. Set "
                    "\"kovy_lsp_server\" in Packages/Kovy/Kovy.sublime-settings."
                    % server
                )
            context.variables["kovy_python"] = python
            context.variables["kovy_server"] = server
            compiler = _compiler_path()
            if compiler:
                context.configuration.initialization_options.set("kovyPath", compiler)

        def _store_all(self):
            session = self.weaksession()
            if session is None:
                return
            for session_view in list(session.session_views_async()):
                view = session_view.view
                if _is_kovy(view):
                    _store_diagnostics(view, session_view.session_buffer)

        def on_initialized_async(self):
            sublime.set_timeout(self._store_all, 100)

        def on_selection_modified_async(self, session_view):
            view = session_view.view
            if _is_kovy(view):
                _store_diagnostics(view, session_view.session_buffer)

        def on_text_changed_async(self, session_buffer):
            for session_view in list(session_buffer.session_views):
                view = session_view.view
                if _is_kovy(view):
                    _store_diagnostics(view, session_buffer)

        def on_server_notification_async(self, notification):
            if notification.get("method") != "textDocument/publishDiagnostics":
                return
            # LSP handles the notification after this hook; wait for the
            # diagnostics list to be updated before refreshing the views.
            sublime.set_timeout(self._store_all, 120)

    KovyLspPlugin.register()
    _LSP_PLUGIN_CLASS = KovyLspPlugin


class KovyEventListener(sublime_plugin.EventListener):

    def on_activated_async(self, view):
        window = view.window()
        if window is None:
            return
        if _is_kovy(view):
            sublime.set_timeout(lambda: _update_details_for_view(view), 0)
        elif view.settings().get("kovy_diagnostics_view"):
            # Re-measure the tab when the user switches to it.
            source_id = _DETAIL_SOURCES.get(window.id())
            source = sublime.View(source_id) if source_id is not None else None
            if (
                source is not None
                and source.is_valid()
                and source.window() == window
            ):
                sublime.set_timeout(
                    lambda: _render_details(window, source, view), 0
                )

    def on_selection_modified_async(self, view):
        if _is_kovy(view) and view.id() in _DIAGNOSTICS:
            sublime.set_timeout(lambda: _update_details_for_view(view), 0)

    def on_close(self, view):
        _DIAGNOSTICS.pop(view.id(), None)
        for window_id, detail_id in list(_DETAIL_VIEWS.items()):
            if detail_id == view.id():
                _DETAIL_VIEWS.pop(window_id, None)
                _DETAIL_SOURCES.pop(window_id, None)
                _DETAIL_NARROW.pop(window_id, None)


def _cleanup_stale_details():
    # Scratch detail views can be restored by the session after a restart.
    # They are ephemeral and should not outlive the editor session.
    for window in sublime.windows():
        for view in list(window.views()):
            if view.settings().get("kovy_diagnostics_view"):
                view.close()


def plugin_loaded():
    _try_register_lsp()
    sublime.set_timeout(_cleanup_stale_details, 300)


def plugin_unloaded():
    global _LSP_PLUGIN_CLASS, _PLUGIN_ACTIVE, _WIDTH_TIMER_ACTIVE
    _PLUGIN_ACTIVE = False
    _WIDTH_TIMER_ACTIVE = False
    if _LSP_PLUGIN_CLASS is not None:
        try:
            _LSP_PLUGIN_CLASS.unregister()
        except Exception:
            pass
        _LSP_PLUGIN_CLASS = None
    _DIAGNOSTICS.clear()
    _DETAIL_VIEWS.clear()
    _DETAIL_SOURCES.clear()
    _DETAIL_NARROW.clear()
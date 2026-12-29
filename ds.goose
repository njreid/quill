// quill/ds.goose — Datastar v1.0.0-RC.1+ attribute helpers and SSE patch framing.
//
// Security S8 Contract:
// - `ds_on_click`, `ds_on`, `ds_show`, and `ds_text` MUST ONLY be called with
//   compile-time string literals, enforced in CI by `scripts/lint_static_ds.py`.
// - All dynamic data MUST flow into Datastar via `ds_signals` (which escapes
//   keys and string values via `write_json_in_attr`).

import .quill;

namespace quill;

// ============================================================================
// Datastar Validation Helpers
// ============================================================================

// Validates a Datastar event specifier (e.g. "click", "submit__prevent", "keydown.window").
fn is_safe_ds_event(event: const u8[:]) -> bool {
    if event.len == 0 {
        return false;
    }
    for b in event {
        let ok = (b >= 'a' && b <= 'z')
            || (b >= 'A' && b <= 'Z')
            || (b >= '0' && b <= '9')
            || b == '-'
            || b == '_'
            || b == '.';
        if !ok {
            return false;
        }
    }
    return true;
}

// Validates a Datastar signal path/name (e.g. "count", "form.email", "is_loading").
fn is_safe_ds_signal_name(signal: const u8[:]) -> bool {
    if signal.len == 0 {
        return false;
    }
    for b in signal {
        let ok = (b >= 'a' && b <= 'z')
            || (b >= 'A' && b <= 'Z')
            || (b >= '0' && b <= '9')
            || b == '_'
            || b == '-'
            || b == '.';
        if !ok {
            return false;
        }
    }
    return true;
}

// Validates that an SSE header value (`id`, `selector`) contains no CR, LF, or NUL.
fn is_safe_sse_header(s: const u8[:]) -> bool {
    for b in s {
        if b == '\r' || b == '\n' || b == '\0' {
            return false;
        }
    }
    return true;
}

// Validates a Datastar v1.0.0-RC.1+ element patch mode against the strict allow-list.
fn is_safe_ds_patch_mode(mode: const u8[:]) -> bool {
    return mode == "outer"
        || mode == "inner"
        || mode == "replace"
        || mode == "prepend"
        || mode == "append"
        || mode == "before"
        || mode == "after"
        || mode == "remove";
}

// ============================================================================
// Datastar Reactive Expression Attributes (S8: Static String Literals Only)
// ============================================================================

// Emits `data-on:click="<escaped expr>"`.
// S8: `expr` MUST be a compile-time string literal (enforced by lint_static_ds.py).
fn ds_on_click(h: Html&, expr: const u8[:]) {
    attr(h, "data-on:click", expr);
}

// Emits `data-on:<event>="<escaped expr>"`.
// S8: `event` and `expr` MUST be compile-time string literals (enforced by lint_static_ds.py).
fn ds_on(h: Html&, event: const u8[:], expr: const u8[:]) {
    assert(h.tag_open);
    assert(is_safe_ds_event(event));
    h.out.append(" data-on:");
    h.out.append(event);
    h.out.append("=\"");
    write_escaped_attr(h.out, expr);
    h.out.push('"');
}

// Emits `data-show="<escaped expr>"`.
// S8: `expr` MUST be a compile-time string literal (enforced by lint_static_ds.py).
fn ds_show(h: Html&, expr: const u8[:]) {
    attr(h, "data-show", expr);
}

// Emits `data-text="<escaped expr>"`.
// S8: `expr` MUST be a compile-time string literal (enforced by lint_static_ds.py).
fn ds_text(h: Html&, expr: const u8[:]) {
    attr(h, "data-text", expr);
}

// ============================================================================
// Datastar Binding & Indicator Attributes
// ============================================================================

// Emits `data-bind="<signal>"` (two-way binding to a Datastar signal).
fn ds_bind(h: Html&, signal: const u8[:]) {
    assert(is_safe_ds_signal_name(signal));
    attr(h, "data-bind", signal);
}

// Emits `data-indicator="<signal>"` (loading/in-flight indicator signal).
fn ds_indicator(h: Html&, signal: const u8[:]) {
    assert(is_safe_ds_signal_name(signal));
    attr(h, "data-indicator", signal);
}

// ============================================================================
// Datastar Signals Builder (`ds_signals` using `write_json_in_attr`)
// ============================================================================

// Zero-alloc JSON object builder writing directly into a single-quoted `data-signals='...'`
// attribute. Every key and string value is escaped through `write_json_in_attr`, ensuring
// zero raw `'`, `"`, `<`, `>`, `&`, control chars, or U+2028/U+2029.
struct Signals {
    out: u8[>..]&,
    count: i64,
}

fn write_signal_key(s: Signals&, key: const u8[:]) {
    if s.count > 0 {
        s.out.push(',');
    }
    s.out.push('"');
    write_json_in_attr(s.out, key);
    s.out.append("\":");
    s.count += 1;
}

// Adds a string signal `"key":"escaped_val"`.
fn field_str(s: Signals&, key: const u8[:], val: const u8[:]) {
    write_signal_key(s, key);
    s.out.push('"');
    write_json_in_attr(s.out, val);
    s.out.push('"');
}

// Adds an `i64` signal `"key":123`.
fn field_i64(s: Signals&, key: const u8[:], val: i64) {
    write_signal_key(s, key);
    format(s.out, val);
}

// Adds a `u64` signal `"key":123`.
fn field_u64(s: Signals&, key: const u8[:], val: u64) {
    write_signal_key(s, key);
    format(s.out, val);
}

// Adds a finite `f64` signal `"key":1.5` (NaN/Infinity degrade safely to `null`).
fn field_f64(s: Signals&, key: const u8[:], val: f64) {
    write_signal_key(s, key);
    if val != val || (val - val) != 0.0 {
        s.out.append("null");
    } else {
        format(s.out, val);
    }
}

// Adds a boolean signal `"key":true` / `"key":false`.
fn field_bool(s: Signals&, key: const u8[:], val: bool) {
    write_signal_key(s, key);
    if val {
        s.out.append("true");
    } else {
        s.out.append("false");
    }
}

// Adds a null signal `"key":null`.
fn field_null(s: Signals&, key: const u8[:]) {
    write_signal_key(s, key);
    s.out.append("null");
}

// Adds a nested JSON object signal `"key":{...}` via trailing block.
fn field_obj<F>(s: Signals&, key: const u8[:]) {
    write_signal_key(s, key);
    s.out.push('{');
    var child = Signals { out: s.out, count: 0 };
    F(child);
    s.out.push('}');
}

// Emits `data-signals='{...}'` using a structured trailing block `{ s => ... }`.
// Temporarily sets `h.tag_open = false` so accidental `h.attr(...)` inside `F` fails loudly.
fn ds_signals<F>(h: Html&) {
    assert(h.tag_open);
    h.tag_open = false;
    h.out.append(" data-signals='{");
    var s = Signals { out: h.out, count: 0 };
    F(s);
    h.out.append("}'");
    h.tag_open = true;
}

// Shorthand: emits `data-signals='{"key":"escaped_val"}'` for a single string signal.
fn ds_signals(h: Html&, key: const u8[:], val: const u8[:]) {
    assert(h.tag_open);
    h.out.append(" data-signals='{\"");
    write_json_in_attr(h.out, key);
    h.out.append("\":\"");
    write_json_in_attr(h.out, val);
    h.out.append("\"}'");
}

// Escapes a pre-serialized JSON object string safely into a double-quoted
// `data-signals="..."` attribute (for pre-encoded JSON from yyjson/codecs).
fn ds_signals_json(h: Html&, raw_json: const u8[:]) {
    attr(h, "data-signals", raw_json);
}

// Emits a safe `<script type="application/json" ...>{...}</script>` block (inspired by
// `a-h/templ` JSONScript and `phlex` json_escape). Because `Signals` escapes `<`, `>`, `&`,
// `'`, `"`, control chars, and U+2028/U+2029 as `\uXXXX`, `</script>` and `<!--` breakouts
// are structurally impossible inside RAWTEXT `<script>` state.
fn json_script<F>(h: Html&, elem_id: const u8[:] = "", csp_nonce: const u8[:] = "") {
    h.close_open_tag();
    h.out.append("<script type=\"application/json\"");
    h.tag_open = true;
    if elem_id.len > 0 {
        id_attr(h, elem_id);
    }
    if csp_nonce.len > 0 {
        attr(h, "nonce", csp_nonce);
    }
    h.close_open_tag();
    h.out.push('{');
    var s = Signals { out: h.out, count: 0 };
    F(s);
    h.out.append("}</script>");
}

// ============================================================================
// Datastar v1.0.0-RC.1+ SSE Patch Framing (`datastar-patch-elements` & `datastar-patch-signals`)
// ============================================================================

// Internal helper: splits `payload` on CRLF (`\r\n`), LF (`\n`), and bare CR (`\r`),
// prefixing every line with `line_prefix` (e.g. `"data: elements "` or `"data: signals "`)
// so multi-line payloads cannot break SSE framing or inject synthetic SSE fields.
// Replaces any raw NUL (`0x00`) with UTF-8 U+FFFD.
fn write_sse_data_lines(out: u8[>..]&, line_prefix: const u8[:], payload: const u8[:]) {
    let n = payload.len;
    var i: i64 = 0;
    while i < n {
        out.append(line_prefix);
        var seg_start = i;
        while i < n && payload[i] != '\n' && payload[i] != '\r' {
            if payload[i] == '\0' {
                if i > seg_start { out.append(payload[seg_start..i]); }
                out.append("\xEF\xBF\xBD");
                i += 1;
                seg_start = i;
            } else {
                i += 1;
            }
        }
        if i > seg_start {
            out.append(payload[seg_start..i]);
        }
        out.push('\n');

        if i < n {
            if payload[i] == '\r' && i + 1 < n && payload[i + 1] == '\n' {
                i += 2;
            } else {
                i += 1;
            }
        }
    }
}

// Formats a Datastar v1.0.0-RC.1+ SSE `datastar-patch-elements` frame into `out`.
// Supports optional `selector` (`data: selector <sel>`), `event_id` (`id: <id>`),
// and `mode` (`data: mode outer|inner|replace|prepend|append|before|after|remove`,
// omitted when default `"outer"` or empty).
// Splits `html_elements` on CRLF (`\r\n`), LF (`\n`), and bare CR (`\r`),
// prefixing every line with `data: elements ` so multi-line payloads cannot
// break SSE framing or inject synthetic SSE fields.
// Replaces any raw NUL (`0x00`) with UTF-8 U+FFFD.
fn write_sse_patch_elements(
    out: u8[>..]&,
    html_elements: const u8[:],
    selector: const u8[:] = "",
    event_id: const u8[:] = "",
    mode: const u8[:] = "",
) {
    out.append("event: datastar-patch-elements\n");
    if event_id.len > 0 {
        assert(is_safe_sse_header(event_id));
        out.append("id: ");
        out.append(event_id);
        out.push('\n');
    }
    if selector.len > 0 {
        assert(is_safe_sse_header(selector));
        out.append("data: selector ");
        out.append(selector);
        out.push('\n');
    }
    if mode.len > 0 {
        assert(is_safe_ds_patch_mode(mode));
        if mode != "outer" {
            out.append("data: mode ");
            out.append(mode);
            out.push('\n');
        }
    }

    if html_elements.len == 0 {
        if mode == "remove" {
            out.push('\n');
        } else {
            out.append("data: elements \n\n");
        }
        return;
    }

    write_sse_data_lines(out, "data: elements ", html_elements);
    out.push('\n');
}

// Convenience helper: renders HTML elements into a scope-freed scratch stack
// and immediately frames them as a Datastar v1.0.0-RC.1+ SSE `datastar-patch-elements` event.
fn write_sse_patch_elements_with<F>(
    out: u8[>..]&,
    selector: const u8[:] = "",
    event_id: const u8[:] = "",
    mode: const u8[:] = "",
) {
    var frag: u8[>..] = [];
    var h = Html { out: frag, tag_open: false };
    F(h);
    h.close_open_tag();
    write_sse_patch_elements(out, frag, selector, event_id, mode);
}

// Formats a Datastar v1.0.0-RC.1+ SSE `datastar-patch-signals` frame into `out`
// using the zero-alloc `Signals` builder (every key and string value is escaped
// through `write_json_in_attr`, guaranteeing single-line JSON with zero CR/LF/NUL).
// Optional `only_if_missing` emits `data: onlyIfMissing true` when true.
fn write_sse_patch_signals<F>(
    out: u8[>..]&,
    only_if_missing: bool = false,
    event_id: const u8[:] = "",
) {
    out.append("event: datastar-patch-signals\n");
    if event_id.len > 0 {
        assert(is_safe_sse_header(event_id));
        out.append("id: ");
        out.append(event_id);
        out.push('\n');
    }
    if only_if_missing {
        out.append("data: onlyIfMissing true\n");
    }
    out.append("data: signals {");
    var s = Signals { out: out, count: 0 };
    F(s);
    out.append("}\n\n");
}

// Formats a Datastar v1.0.0-RC.1+ SSE `datastar-patch-signals` frame from a
// pre-serialized JSON object string. Splits on CRLF/LF/CR and prefixes every
// line with `data: signals ` so multi-line JSON cannot break SSE framing.
fn write_sse_patch_signals_json(
    out: u8[>..]&,
    raw_json: const u8[:],
    only_if_missing: bool = false,
    event_id: const u8[:] = "",
) {
    out.append("event: datastar-patch-signals\n");
    if event_id.len > 0 {
        assert(is_safe_sse_header(event_id));
        out.append("id: ");
        out.append(event_id);
        out.push('\n');
    }
    if only_if_missing {
        out.append("data: onlyIfMissing true\n");
    }
    if raw_json.len == 0 {
        out.append("data: signals {}\n\n");
        return;
    }
    write_sse_data_lines(out, "data: signals ", raw_json);
    out.push('\n');
}

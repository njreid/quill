// quill — Standalone pure Goose zero-allocation trailing-block HTML builder.
// Writes escaped UTF-8 HTML directly into a caller-supplied `u8[>..]` scratch stack.
//
// Security properties:
// - Text and attribute values are strictly escaped by default (`& < > " '`, NUL -> U+FFFD).
// - Tag names (`is_safe_tag_name`) and attribute names (`is_safe_attr_name`) are validated
//   against strict safe ASCII character sets (WHATWG HTML5 §13.2.5.6).
// - `url_attr_safe`, `href_safe`, `src_safe`, `action_safe`, and `formaction_safe` enforce a
//   strict URL allow-list (`http`, `https`, `mailto`, `tel`, and relative URLs without leading `\`)
//   while ignoring leading/scheme-embedded ASCII whitespace & control chars.
// - `comment` neutralizes `>`, `--`, and NUL per WHATWG §13.1.6.
// - `write_json_in_attr` escapes JSON strings safely for single- or double-quoted HTML
//   attributes (`<`, `>`, `&`, `'`, `"`, `\`, control chars 0x00..0x1F / 0x7F, U+2028, U+2029).
// - Raw HTML requires an explicit, auditable `raw_html_unsafe` call.

namespace quill;

// ============================================================================
// Pure Escaping & Validation Primitives (Zero-Alloc, Effect-Free)
// ============================================================================

// Escapes UTF-8 HTML text content directly into `out`.
// Escapes `&`, `<`, `>`, `"`, `'` and replaces raw NUL (`0x00`) with UTF-8 U+FFFD.
fn write_escaped_text(out: u8[>..]&, s: const u8[:]) {
    let n = s.len;
    var start: i64 = 0;
    var i: i64 = 0;
    while i < n {
        let b = s[i];
        if b == '&' {
            if i > start { out.append(s[start..i]); }
            out.append("&amp;");
            i += 1;
            start = i;
        } else if b == '<' {
            if i > start { out.append(s[start..i]); }
            out.append("&lt;");
            i += 1;
            start = i;
        } else if b == '>' {
            if i > start { out.append(s[start..i]); }
            out.append("&gt;");
            i += 1;
            start = i;
        } else if b == '"' {
            if i > start { out.append(s[start..i]); }
            out.append("&quot;");
            i += 1;
            start = i;
        } else if b == '\'' {
            if i > start { out.append(s[start..i]); }
            out.append("&#x27;");
            i += 1;
            start = i;
        } else if b == '\0' {
            if i > start { out.append(s[start..i]); }
            out.append("\xEF\xBF\xBD");
            i += 1;
            start = i;
        } else {
            i += 1;
        }
    }
    if start < n {
        out.append(s[start..n]);
    }
}

// Escapes a UTF-8 HTML attribute value directly into `out` (safe inside `"..."` or `'...'`).
// Escapes `&`, `<`, `>`, `"`, `'` and replaces raw NUL (`0x00`) with UTF-8 U+FFFD.
fn write_escaped_attr(out: u8[>..]&, s: const u8[:]) {
    write_escaped_text(out, s);
}

// Validates that an HTML attribute name is non-empty and contains only safe ASCII
// attribute characters `[A-Za-z0-9_:\-\.]` (preventing whitespace/quote/tag injection).
fn is_safe_attr_name(name: const u8[:]) -> bool {
    if name.len == 0 {
        return false;
    }
    for b in name {
        let ok = (b >= 'a' && b <= 'z')
            || (b >= 'A' && b <= 'Z')
            || (b >= '0' && b <= '9')
            || b == '-'
            || b == '_'
            || b == ':'
            || b == '.';
        if !ok {
            return false;
        }
    }
    return true;
}

// Validates that an HTML/SVG tag name starts with an ASCII letter `[A-Za-z]`
// (per WHATWG HTML5 §13.2.5.6) and contains only `[A-Za-z0-9:\-]`.
fn is_safe_tag_name(tag: const u8[:]) -> bool {
    if tag.len == 0 {
        return false;
    }
    let first = tag[0];
    let first_alpha = (first >= 'a' && first <= 'z') || (first >= 'A' && first <= 'Z');
    if !first_alpha {
        return false;
    }
    for i in 1..tag.len {
        let b = tag[i];
        let ok = (b >= 'a' && b <= 'z')
            || (b >= 'A' && b <= 'Z')
            || (b >= '0' && b <= '9')
            || b == '-'
            || b == ':';
        if !ok {
            return false;
        }
    }
    return true;
}

// Validates that a URL is safe for executable URL attributes (`href`, `src`, `action`, `formaction`).
// Uses a strict allow-list matching Go `html/template` and `a-h/templ`:
// - Relative URLs (no scheme before '/', '?', '#') are allowed, except backslash-prefixed
//   open-redirect forms (`\\evil.com`).
// - Schemed URLs MUST match one of `http`, `https`, `mailto`, or `tel` (case-insensitive,
//   stripping leading and scheme-embedded ASCII whitespace and control chars 0x00..0x20, 0x7F).
// Automatically blocks `javascript:`, `data:`, `vbscript:`, `file:`, `blob:`, `about:`, etc.
fn is_safe_url(url: const u8[:]) -> bool {
    let n = url.len;
    var i: i64 = 0;

    // Skip leading ASCII whitespace and control characters.
    while i < n && (url[i] <= 0x20 || url[i] == 0x7F) {
        i += 1;
    }

    // Reject leading backslash (browsers treat `\\host` as protocol-relative `//host`).
    if i < n && url[i] == '\\' {
        return false;
    }

    // Collect normalized scheme characters up to ':'.
    // Stop early on '/', '?', or '#' because those indicate a relative URL with no scheme.
    var scheme: u8[..16] = [];
    var found_colon = false;
    var scheme_overflow = false;
    while i < n {
        let b = url[i];
        if b == ':' {
            found_colon = true;
            break;
        }
        if b == '/' || b == '?' || b == '#' {
            break;
        }
        if b <= 0x20 || b == 0x7F {
            i += 1;
            continue;
        }
        let lo: u8 = if b >= 'A' && b <= 'Z' { b + 32 } else { b };
        if scheme.len < 16 {
            scheme.push(lo);
        } else {
            scheme_overflow = true;
        }
        i += 1;
    }

    if !found_colon {
        return true;
    }
    if scheme_overflow {
        return false;
    }
    let sv: const u8[:] = scheme;
    return sv == "http" || sv == "https" || sv == "mailto" || sv == "tel";
}

// Escapes a UTF-8 string as JSON string content safe inside single- or double-quoted
// HTML attributes (and safe against `</script>` breakouts).
// Does NOT emit surrounding `"` quotes so output contains zero raw `'`, `"`, `<`, `>`, `&`,
// control bytes (`0x00..0x1F`, `0x7F`), or JS line terminators (U+2028, U+2029).
fn write_json_in_attr(out: u8[>..]&, s: const u8[:]) {
    let hex = "0123456789abcdef";
    let n = s.len;
    var start: i64 = 0;
    var i: i64 = 0;
    while i < n {
        let b = s[i];
        if b == '"' {
            if i > start { out.append(s[start..i]); }
            out.append("\\u0022");
            i += 1;
            start = i;
        } else if b == '\'' {
            if i > start { out.append(s[start..i]); }
            out.append("\\u0027");
            i += 1;
            start = i;
        } else if b == '<' {
            if i > start { out.append(s[start..i]); }
            out.append("\\u003c");
            i += 1;
            start = i;
        } else if b == '>' {
            if i > start { out.append(s[start..i]); }
            out.append("\\u003e");
            i += 1;
            start = i;
        } else if b == '&' {
            if i > start { out.append(s[start..i]); }
            out.append("\\u0026");
            i += 1;
            start = i;
        } else if b == '\\' {
            if i > start { out.append(s[start..i]); }
            out.append("\\\\");
            i += 1;
            start = i;
        } else if b == 0x08 {
            if i > start { out.append(s[start..i]); }
            out.append("\\b");
            i += 1;
            start = i;
        } else if b == '\t' {
            if i > start { out.append(s[start..i]); }
            out.append("\\t");
            i += 1;
            start = i;
        } else if b == '\n' {
            if i > start { out.append(s[start..i]); }
            out.append("\\n");
            i += 1;
            start = i;
        } else if b == 0x0C {
            if i > start { out.append(s[start..i]); }
            out.append("\\f");
            i += 1;
            start = i;
        } else if b == '\r' {
            if i > start { out.append(s[start..i]); }
            out.append("\\r");
            i += 1;
            start = i;
        } else if b < 0x20 || b == 0x7F {
            if i > start { out.append(s[start..i]); }
            out.append("\\u00");
            out.push(hex[(b >> 4) & 0x0F]);
            out.push(hex[b & 0x0F]);
            i += 1;
            start = i;
        } else if b == 0xE2 && i + 2 < n && s[i + 1] == 0x80 && (s[i + 2] == 0xA8 || s[i + 2] == 0xA9) {
            if i > start { out.append(s[start..i]); }
            if s[i + 2] == 0xA8 {
                out.append("\\u2028");
            } else {
                out.append("\\u2029");
            }
            i += 3;
            start = i;
        } else {
            i += 1;
        }
    }
    if start < n {
        out.append(s[start..n]);
    }
}

// ============================================================================
// Core Streaming HTML Builder (`Html`)
// ============================================================================

// Zero-overhead streaming HTML writer backed directly by a caller-owned `u8[>..]` stack.
struct Html {
    out: u8[>..]&,
    tag_open: bool,
}

// Constructs an `Html` writer targeting `out`.
fn writer(out: u8[>..]&) -> Html {
    return Html { out: out, tag_open: false };
}

// Closes the currently open start tag (`>`) if attributes were still being emitted.
fn close_open_tag(h: Html&) {
    if h.tag_open {
        h.out.push('>');
        h.tag_open = false;
    }
}

// Renders an HTML fragment directly into `out` via a trailing block `{ h => ... }`.
fn render<F>(out: u8[>..]&) {
    var h = Html { out: out, tag_open: false };
    F(h);
    h.close_open_tag();
}

// Renders a full HTML5 document prefixed with `<!DOCTYPE html>` into `out`.
fn document<F>(out: u8[>..]&) {
    out.append("<!DOCTYPE html>");
    var h = Html { out: out, tag_open: false };
    F(h);
    h.close_open_tag();
}

// Generic container element `<tag ...>...</tag>` with trailing block.
fn elem<F>(h: Html&, tag: const u8[:]) {
    assert(is_safe_tag_name(tag));
    h.close_open_tag();
    h.out.push('<');
    h.out.append(tag);
    h.tag_open = true;
    F();
    h.close_open_tag();
    h.out.append("</");
    h.out.append(tag);
    h.out.push('>');
}

// Generic void element `<tag ...>` with trailing block for attributes ONLY.
// Asserts `h.tag_open` after `F()` so accidentally emitting children or text fails loudly.
fn void_elem<F>(h: Html&, tag: const u8[:]) {
    assert(is_safe_tag_name(tag));
    h.close_open_tag();
    h.out.push('<');
    h.out.append(tag);
    h.tag_open = true;
    F();
    assert(h.tag_open);
    h.close_open_tag();
}

// Generic void element `<tag>` without attributes.
fn void_elem(h: Html&, tag: const u8[:]) {
    assert(is_safe_tag_name(tag));
    h.close_open_tag();
    h.out.push('<');
    h.out.append(tag);
    h.out.push('>');
}

// ============================================================================
// Text, Formatted Values, Comments & Explicit Raw HTML
// ============================================================================

// Emits a safe HTML5 comment `<!-- ... -->` (WHATWG §13.1.6 compliant).
// Neutralizes `>`, `--` (breaking `-->`, `--!>`, `<!--`), and raw NUL (`\x00` -> U+FFFD).
fn comment(h: Html&, body: const u8[:]) {
    h.close_open_tag();
    h.out.append("<!-- ");
    var prev_dash = false;
    for b in body {
        if b == 0 {
            h.out.append("\xEF\xBF\xBD");
            prev_dash = false;
        } else if b == '>' {
            h.out.append("&gt;");
            prev_dash = false;
        } else if b == '-' {
            if prev_dash {
                h.out.push(' ');
            }
            h.out.push('-');
            prev_dash = true;
        } else {
            h.out.push(b);
            prev_dash = false;
        }
    }
    h.out.append(" -->");
}

// Emits HTML-escaped UTF-8 text inside the current element.
fn text(h: Html&, s: const u8[:]) {
    h.close_open_tag();
    write_escaped_text(h.out, s);
}

// Emits a decimal `i64` directly into the scratch buffer (zero-alloc).
fn text_i64(h: Html&, v: i64) {
    h.close_open_tag();
    format(h.out, v);
}

// Emits a decimal `u64` directly into the scratch buffer (zero-alloc).
fn text_u64(h: Html&, v: u64) {
    h.close_open_tag();
    format(h.out, v);
}

// Emits raw, unescaped HTML verbatim. Only use for trusted, pre-sanitized markup.
fn raw_html_unsafe(h: Html&, raw: const u8[:]) {
    h.close_open_tag();
    h.out.append(raw);
}

// ============================================================================
// Attributes (Must Be Emitted Before Children/Text Inside an Element Block)
// ============================================================================

// Emits an attribute ` name="escaped_value"`. Must be called while the start tag is open.
fn attr(h: Html&, name: const u8[:], value: const u8[:]) {
    assert(h.tag_open);
    assert(is_safe_attr_name(name));
    h.out.push(' ');
    h.out.append(name);
    h.out.append("=\"");
    write_escaped_attr(h.out, value);
    h.out.push('"');
}

// Emits an integer attribute ` name="123"`.
fn attr_i64(h: Html&, name: const u8[:], value: i64) {
    assert(h.tag_open);
    assert(is_safe_attr_name(name));
    h.out.push(' ');
    h.out.append(name);
    h.out.append("=\"");
    format(h.out, value);
    h.out.push('"');
}

// Emits an unsigned integer attribute ` name="123"`.
fn attr_u64(h: Html&, name: const u8[:], value: u64) {
    assert(h.tag_open);
    assert(is_safe_attr_name(name));
    h.out.push(' ');
    h.out.append(name);
    h.out.append("=\"");
    format(h.out, value);
    h.out.push('"');
}

// Emits an attribute ` name="escaped_value"` only when `enabled` is true.
fn attr_if(h: Html&, name: const u8[:], value: const u8[:], enabled: bool) {
    assert(h.tag_open);
    assert(is_safe_attr_name(name));
    if enabled {
        attr(h, name, value);
    }
}

// Emits a boolean HTML attribute ` name` when `enabled` is true.
fn bool_attr(h: Html&, name: const u8[:], enabled: bool = true) {
    assert(h.tag_open);
    assert(is_safe_attr_name(name));
    if enabled {
        h.out.push(' ');
        h.out.append(name);
    }
}

// Zero-allocation conditional class-list builder (`h.classes() { c => ... }`).
// Trims leading/trailing HTML ASCII whitespace and omits `class` entirely if none are added.
struct Classes {
    out: u8[>..]&,
    count: i64,
}

fn is_html_space(b: u8) -> bool {
    return b == ' ' || b == '\t' || b == '\n' || b == '\r' || b == 0x0C;
}

// Appends a class token (trimmed of leading/trailing ASCII whitespace) if non-empty.
fn add(c: Classes&, token: const u8[:]) {
    var s: i64 = 0;
    var e: i64 = token.len;
    while s < e && is_html_space(token[s]) {
        s += 1;
    }
    while e > s && is_html_space(token[e - 1]) {
        e -= 1;
    }
    if s >= e {
        return;
    }
    if c.count == 0 {
        c.out.append(" class=\"");
    } else {
        c.out.push(' ');
    }
    write_escaped_attr(c.out, token[s..e]);
    c.count += 1;
}

// Conditionally appends a class token when `enabled` is true.
fn add_if(c: Classes&, token: const u8[:], enabled: bool) {
    if enabled {
        add(c, token);
    }
}

// Emits a conditional `class="..."` attribute using a trailing block `{ c => ... }`.
// Temporarily sets `h.tag_open = false` inside `F` so stray `h.attr(...)` calls fail loudly.
// Emits nothing if zero non-blank classes are added (no empty `class=""` or stray spaces).
fn classes<F>(h: Html&) {
    assert(h.tag_open);
    h.tag_open = false;
    let start_len = h.out.len;
    var c = Classes { out: h.out, count: 0 };
    F(c);
    if h.out.len > start_len {
        h.out.push('"');
    }
    h.tag_open = true;
}

fn class_attr(h: Html&, classes_str: const u8[:]) { attr(h, "class", classes_str); }
fn id_attr(h: Html&, id: const u8[:]) { attr(h, "id", id); }
fn name_attr(h: Html&, name: const u8[:]) { attr(h, "name", name); }
fn type_attr(h: Html&, kind: const u8[:]) { attr(h, "type", kind); }
fn value_attr(h: Html&, val: const u8[:]) { attr(h, "value", val); }
fn placeholder_attr(h: Html&, val: const u8[:]) { attr(h, "placeholder", val); }
fn role_attr(h: Html&, val: const u8[:]) { attr(h, "role", val); }
fn for_attr(h: Html&, target_id: const u8[:]) { attr(h, "for", target_id); }

// Generic safe URL attribute helper (covers `href`, `src`, `action`, `formaction`, `poster`,
// `cite`, `xlink:href`, `<object data>`, etc.). Replaces disallowed schemes with `fallback`.
fn url_attr_safe(h: Html&, name: const u8[:], url: const u8[:], fallback: const u8[:] = "#") {
    if is_safe_url(url) {
        attr(h, name, url);
    } else {
        attr(h, name, fallback);
    }
}

fn href_safe(h: Html&, url: const u8[:]) { url_attr_safe(h, "href", url, "#"); }
fn src_safe(h: Html&, url: const u8[:]) { url_attr_safe(h, "src", url, ""); }
fn action_safe(h: Html&, url: const u8[:]) { url_attr_safe(h, "action", url, "#"); }
fn formaction_safe(h: Html&, url: const u8[:]) { url_attr_safe(h, "formaction", url, "#"); }

// ============================================================================
// Standard Container Elements
// ============================================================================

fn html<F>(h: Html&) { elem(h, "html", F); }
fn head<F>(h: Html&) { elem(h, "head", F); }
fn title<F>(h: Html&) { elem(h, "title", F); }
fn body<F>(h: Html&) { elem(h, "body", F); }
fn div<F>(h: Html&) { elem(h, "div", F); }
fn span<F>(h: Html&) { elem(h, "span", F); }
fn p<F>(h: Html&) { elem(h, "p", F); }
fn section<F>(h: Html&) { elem(h, "section", F); }
fn header<F>(h: Html&) { elem(h, "header", F); }
fn footer<F>(h: Html&) { elem(h, "footer", F); }
// Note: Goose drops any top-level `fn main` in imported files (even inside a namespace),
// so HTML `<main>` is exposed as `main_el` (or via `h.elem("main") { ... }`).
fn main_el<F>(h: Html&) { elem(h, "main", F); }
fn nav<F>(h: Html&) { elem(h, "nav", F); }
fn article<F>(h: Html&) { elem(h, "article", F); }
fn aside<F>(h: Html&) { elem(h, "aside", F); }
fn h1<F>(h: Html&) { elem(h, "h1", F); }
fn h2<F>(h: Html&) { elem(h, "h2", F); }
fn h3<F>(h: Html&) { elem(h, "h3", F); }
fn h4<F>(h: Html&) { elem(h, "h4", F); }
fn h5<F>(h: Html&) { elem(h, "h5", F); }
fn h6<F>(h: Html&) { elem(h, "h6", F); }
fn ul<F>(h: Html&) { elem(h, "ul", F); }
fn ol<F>(h: Html&) { elem(h, "ol", F); }
fn li<F>(h: Html&) { elem(h, "li", F); }
fn table<F>(h: Html&) { elem(h, "table", F); }
fn thead<F>(h: Html&) { elem(h, "thead", F); }
fn tbody<F>(h: Html&) { elem(h, "tbody", F); }
fn tfoot<F>(h: Html&) { elem(h, "tfoot", F); }
fn tr<F>(h: Html&) { elem(h, "tr", F); }
fn th<F>(h: Html&) { elem(h, "th", F); }
fn td<F>(h: Html&) { elem(h, "td", F); }
fn form<F>(h: Html&) { elem(h, "form", F); }
fn label<F>(h: Html&) { elem(h, "label", F); }
fn button<F>(h: Html&) { elem(h, "button", F); }
fn a<F>(h: Html&) { elem(h, "a", F); }
fn template<F>(h: Html&) { elem(h, "template", F); }
fn select<F>(h: Html&) { elem(h, "select", F); }
fn option<F>(h: Html&) { elem(h, "option", F); }
fn textarea<F>(h: Html&) { elem(h, "textarea", F); }
fn strong<F>(h: Html&) { elem(h, "strong", F); }
fn em<F>(h: Html&) { elem(h, "em", F); }
fn code<F>(h: Html&) { elem(h, "code", F); }
fn pre<F>(h: Html&) { elem(h, "pre", F); }

// ============================================================================
// Standard HTML5 Void Elements (With Optional Trailing Attribute Block)
// ============================================================================

fn area<F>(h: Html&) { void_elem(h, "area", F); }
fn area(h: Html&) { void_elem(h, "area"); }

fn base<F>(h: Html&) { void_elem(h, "base", F); }
fn base(h: Html&) { void_elem(h, "base"); }

fn br<F>(h: Html&) { void_elem(h, "br", F); }
fn br(h: Html&) { void_elem(h, "br"); }

fn col<F>(h: Html&) { void_elem(h, "col", F); }
fn col(h: Html&) { void_elem(h, "col"); }

fn embed<F>(h: Html&) { void_elem(h, "embed", F); }
fn embed(h: Html&) { void_elem(h, "embed"); }

fn hr<F>(h: Html&) { void_elem(h, "hr", F); }
fn hr(h: Html&) { void_elem(h, "hr"); }

fn img<F>(h: Html&) { void_elem(h, "img", F); }

fn input<F>(h: Html&) { void_elem(h, "input", F); }
fn input(h: Html&) { void_elem(h, "input"); }

fn link<F>(h: Html&) { void_elem(h, "link", F); }
fn link(h: Html&) { void_elem(h, "link"); }

fn meta<F>(h: Html&) { void_elem(h, "meta", F); }
fn meta(h: Html&) { void_elem(h, "meta"); }

fn source<F>(h: Html&) { void_elem(h, "source", F); }
fn source(h: Html&) { void_elem(h, "source"); }

fn track<F>(h: Html&) { void_elem(h, "track", F); }
fn track(h: Html&) { void_elem(h, "track"); }

fn wbr<F>(h: Html&) { void_elem(h, "wbr", F); }
fn wbr(h: Html&) { void_elem(h, "wbr"); }

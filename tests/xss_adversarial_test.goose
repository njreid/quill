// xss_adversarial_test.goose — Adversarial OWASP XSS & Datastar injection corpus
// verifying `quill` escaping, safe URL enforcement, `write_json_in_attr`, and SSE framing.

import quill from "..";
import quill.ds;

fn contains_bytes(haystack: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > haystack.len { return false; }
    let limit = haystack.len - needle.len + 1;
    for i in limit {
        if haystack[i..i + needle.len] == needle {
            return true;
        }
    }
    return false;
}

fn has_zero_nul_bytes(buf: const u8[:]) -> bool {
    for b in buf {
        if b == 0 { return false; }
    }
    return true;
}

fn test_owasp_html_body_and_attr_breakouts() {
    let corpus = [
        "<script>alert(1)</script>",
        "\"><img src=x onerror=alert(1)>",
        "' autofocus onfocus='alert(1)",
        "</title><script>alert(1)</script>",
        "</textarea><svg/onload=alert(1)>",
        "<!--><script>alert(1)</script>-->",
        "<img src=\"x\" onerror=\"alert(&#x27;xss&#x27;)\">",
        "a\x00<script>alert(1)</script>",
        "\" onclick=\"alert(1)\" data-x=\"",
        "' onmouseover='alert(1)' data-y='",
    ];

    var out: u8[>..] = [];
    for payload in corpus {
        // 1. HTML body text escaping
        out.clear();
        quill::render(out) { h =>
            h.div() { h.text(payload); }
        }
        assert(has_zero_nul_bytes(out));
        // Only the wrapper `<div>` and `</div>` tags may exist: no raw `<` or `>` inside!
        let inner = out[5..out.len - 6];
        assert(!contains_bytes(inner, "<"));
        assert(!contains_bytes(inner, ">"));
        assert(!contains_bytes(inner, "\""));
        assert(!contains_bytes(inner, "'"));

        // 2. HTML attribute value escaping
        out.clear();
        quill::render(out) { h =>
            h.div() {
                h.attr("title", payload);
                h.text("ok");
            }
        }
        assert(has_zero_nul_bytes(out));
        // Slice out the attribute value inside `<div title="...">ok</div>`
        let prefix = "<div title=\"";
        let suffix = "\">ok</div>";
        assert(out[..prefix.len] == prefix);
        assert(out[out.len - suffix.len..] == suffix);
        let attr_val = out[prefix.len..out.len - suffix.len];
        assert(!contains_bytes(attr_val, "\""));
        assert(!contains_bytes(attr_val, "'"));
        assert(!contains_bytes(attr_val, "<"));
        assert(!contains_bytes(attr_val, ">"));
    }
}

fn test_adversarial_url_schemes() {
    let evil_urls = [
        "javascript:alert(1)",
        "JAVASCRIPT:alert(1)",
        "  JaVaScRiPt:alert(1)",
        "\t\n\r\x01\x00JaVaScRiPt:alert(1)",
        "java\tscript:alert(1)",
        "java\nscript:alert(1)",
        "java\rscript:alert(1)",
        "java\x00script:alert(1)",
        "j\ta\nv\ra\x01s\x02c\x03ript:alert(1)",
        "javascript :alert(1)",
        "javascript:javascript:alert(1)",
        "data:text/html,<script>alert(1)</script>",
        "  DATA:text/html;base64,PHNjcmlwdD4=",
        "\x0B\x0Cda\tta:text/html,xss",
        "vbscript:MsgBox(1)",
        "  VbScRiPt:msgbox(1)",
        "\t\nvb\tscript:msgbox(1)",
        // Strict allow-list rejections (inspired by Go html/template & a-h/templ)
        "file:///etc/passwd",
        "blob:https://example.com/uuid",
        "about:blank",
        "about:srcdoc",
        "jscript:alert(1)",
        "livescript:alert(1)",
        "ms-msdt:/id",
        "\\\\evil.com/phish",
        "  \\\\evil.com/phish",
        ":foo",
        "very-long-disallowed-custom-scheme-name:payload",
        // >20 leading/embedded control bytes before/inside scheme
        "\x00\x01\x02\x03\x04\x05\x06\x07\x08\t\n\x0B\x0C\r\x0E\x0F\x10\x11\x12\x13\x14\x15javascript:alert(1)",
    ];

    var out: u8[>..] = [];
    for u in evil_urls {
        assert(!quill::is_safe_url(u));

        out.clear();
        quill::render(out) { h =>
            h.a() { h.href_safe(u); h.text("click"); }
        }
        assert(out[..] == "<a href=\"#\">click</a>");

        out.clear();
        quill::render(out) { h =>
            h.img() { h.src_safe(u); }
        }
        assert(out[..] == "<img src=\"\">");

        out.clear();
        quill::render(out) { h =>
            h.form() { h.action_safe(u); }
        }
        assert(out[..] == "<form action=\"#\"></form>");

        out.clear();
        quill::render(out) { h =>
            h.button() { h.formaction_safe(u); }
        }
        assert(out[..] == "<button formaction=\"#\"></button>");
    }

    // Entity-obfuscated URLs: either rejected or `&` is strictly escaped to `&amp;`
    // so the browser HTML parser never decodes `&#58;` / `&#106;` / `&colon;` into `javascript:`.
    let entity_urls = [
        "javascript&#58;alert(1)",
        "&#106;avascript:alert(1)",
        "javascript&colon;alert(1)",
    ];
    for eu in entity_urls {
        out.clear();
        quill::render(out) { h =>
            h.a() { h.href_safe(eu); }
        }
        assert(!contains_bytes(out, "&#58;"));
        assert(!contains_bytes(out, "&#106;"));
        assert(!contains_bytes(out, "&colon;"));
    }

    // Safe URLs must be permitted and properly HTML-attribute-escaped.
    let safe_urls = [
        "https://example.com/search?q=javascript:1&a=<b>",
        "http://example.org/path",
        "/matters/javascript:123",
        "?next=javascript:alert(1)",
        "#javascript:section",
        "mailto:alice@example.com",
        "tel:+15551234567",
        "relative/file.html",
        "//cdn.example.com/app.js",
        "",
    ];
    for u in safe_urls {
        assert(quill::is_safe_url(u));
    }

    out.clear();
    quill::render(out) { h =>
        h.a() { h.href_safe("https://example.com/?a=1&b=\"x\""); }
    }
    assert(out[..] == "<a href=\"https://example.com/?a=1&amp;b=&quot;x&quot;\"></a>");
}

fn test_every_position_url_control_injection() {
    // Inject every ASCII control/whitespace byte at every index 0..scheme.len of
    // `javascript:`, `data:`, and `vbscript:` (inspired by a-h/templ & Go html/template).
    let schemes = ["javascript", "data", "vbscript"];
    let controls = "\t\n\r \x00\x0B\x0C\x7F";
    var buf: u8[>..] = [];

    for scheme in schemes {
        for pos in scheme.len + 1 {
            for ctrl in controls {
                buf.clear();
                if pos > 0 {
                    buf.append(scheme[..pos]);
                }
                buf.push(ctrl);
                if pos < scheme.len {
                    buf.append(scheme[pos..]);
                }
                buf.append(":alert(1)");
                assert(!quill::is_safe_url(buf[..]));
            }
        }
    }
}

fn test_rcdata_element_breakouts() {
    // RCDATA elements (`<title>`, `<textarea>`) and `<noscript>` must escape `<` and `>`
    // so closing-tag breakouts cannot inject active `<script>` or event handlers.
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.title() { h.text("</title><script>alert(1)</script>"); };
    };
    assert(out[..] == "<title>&lt;/title&gt;&lt;script&gt;alert(1)&lt;/script&gt;</title>");

    out.clear();
    quill::render(out) { h =>
        h.title() { h.text("</TiTlE ><img src=x onerror=alert(1)>"); };
    };
    assert(out[..] == "<title>&lt;/TiTlE &gt;&lt;img src=x onerror=alert(1)&gt;</title>");

    out.clear();
    quill::render(out) { h =>
        h.textarea() { h.text("</textarea><img src=x onerror=alert(1)>"); };
    };
    assert(out[..] == "<textarea>&lt;/textarea&gt;&lt;img src=x onerror=alert(1)&gt;</textarea>");

    out.clear();
    quill::render(out) { h =>
        h.elem("noscript") {
            h.img() {
                h.src_safe("/fallback.png");
                h.attr("alt", "</noscript><script>alert(1)</script>");
            };
        };
    };
    assert(out[..] == "<noscript><img src=\"/fallback.png\" alt=\"&lt;/noscript&gt;&lt;script&gt;alert(1)&lt;/script&gt;\"></noscript>");
}

fn test_adversarial_json_in_attr_and_ds_signals() {
    let payloads = [
        "</script><script>alert(1)</script>",
        "'}) ; alert(1); //",
        "\"}} onclick=\"alert(1)",
        "<!-- --><img src=x onerror=alert(1)>",
        "line\xE2\x80\xA8sep\xE2\x80\xA9para",
        "nul\x00byte\x01\x02\x1F\x7Fend",
        "\\u0027'\"&<>",
    ];

    var out: u8[>..] = [];
    for p in payloads {
        out.clear();
        quill::render(out) { h =>
            h.div() {
                h.ds_signals() { s =>
                    s.field_str("untrusted", p);
                    s.field_str(p, "key_attack");
                }
                h.text("safe");
            }
        }
        assert(has_zero_nul_bytes(out));

        // Verify attribute structure: `<div data-signals='{...}'>safe</div>`
        let prefix = "<div data-signals='";
        let suffix = "'>safe</div>";
        assert(out[..prefix.len] == prefix);
        assert(out[out.len - suffix.len..] == suffix);

        let attr_body = out[prefix.len..out.len - suffix.len];
        // No single quote, no `<`, no `>`, no `&`, no raw control chars, no raw U+2028/U+2029!
        assert(!contains_bytes(attr_body, "'"));
        assert(!contains_bytes(attr_body, "<"));
        assert(!contains_bytes(attr_body, ">"));
        assert(!contains_bytes(attr_body, "&"));
        assert(!contains_bytes(attr_body, "</script>"));
        assert(!contains_bytes(attr_body, "\xE2\x80\xA8"));
        assert(!contains_bytes(attr_body, "\xE2\x80\xA9"));
        for b in attr_body {
            assert(b >= 0x20 && b != 0x7F);
        }
    }
}

fn test_adversarial_sse_framing_injection() {
    let hostile_html = "<div>ok</div>\nevent: datastar-execute-script\ndata: script alert(1)\n\n\r\nevent: evil\rdata: x\x00y";
    var sse: u8[>..] = [];
    quill::write_sse_patch_elements(sse, hostile_html, "#box", "evt-1", "inner");

    assert(has_zero_nul_bytes(sse));
    // Must end with blank-line SSE frame terminator `\n\n`.
    assert(sse.len >= 2 && sse[sse.len - 2] == '\n' && sse[sse.len - 1] == '\n');

    // Parse every line of the emitted SSE frame before the final blank line:
    // Line 0: `event: datastar-patch-elements`
    // Line 1: `id: evt-1`
    // Line 2: `data: selector #box`
    // Line 3: `data: mode inner`
    // Every subsequent non-empty line MUST start with `data: elements ` — ZERO injected SSE events!
    var line_no = 0;
    var i: i64 = 0;
    let body_end = sse.len - 1; // exclude the final blank line's `\n`
    while i < body_end {
        var line_start = i;
        while i < body_end && sse[i] != '\n' {
            assert(sse[i] != '\r'); // no bare CR allowed in SSE output
            i += 1;
        }
        let line = sse[line_start..i];
        if line_no == 0 {
            assert(line == "event: datastar-patch-elements");
        } else if line_no == 1 {
            assert(line == "id: evt-1");
        } else if line_no == 2 {
            assert(line == "data: selector #box");
        } else if line_no == 3 {
            assert(line == "data: mode inner");
        } else {
            let pfx = "data: elements ";
            assert(line.len >= pfx.len);
            assert(line[..pfx.len] == pfx);
        }
        line_no += 1;
        i += 1;
    }
    assert(line_no >= 8);

    // Patch-signals SSE injection defense: hostile multiline/NUL values stay single-line escaped JSON
    var sig_sse: u8[>..] = [];
    quill::write_sse_patch_signals(sig_sse, true, "sig-1") { s =>
        s.field_str("evil", "ok\nevent: datastar-patch-elements\ndata: elements <script>alert(1)</script>\r\n\x00");
    };
    assert(has_zero_nul_bytes(sig_sse));
    assert(sig_sse.len >= 2 && sig_sse[sig_sse.len - 2] == '\n' && sig_sse[sig_sse.len - 1] == '\n');
    var sig_lines = 0;
    var si: i64 = 0;
    let sig_end = sig_sse.len - 1;
    while si < sig_end {
        var ls = si;
        while si < sig_end && sig_sse[si] != '\n' {
            assert(sig_sse[si] != '\r');
            si += 1;
        }
        let l = sig_sse[ls..si];
        if sig_lines == 0 {
            assert(l == "event: datastar-patch-signals");
        } else if sig_lines == 1 {
            assert(l == "id: sig-1");
        } else if sig_lines == 2 {
            assert(l == "data: onlyIfMissing true");
        } else {
            let pfx = "data: signals ";
            assert(l.len >= pfx.len && l[..pfx.len] == pfx);
        }
        sig_lines += 1;
        si += 1;
    }
    assert(sig_lines == 4);

    // Pre-serialized multi-line JSON injection defense
    var raw_sig: u8[>..] = [];
    quill::write_sse_patch_signals_json(raw_sig, "{\"a\":1}\nevent: evil\r\ndata: x\x00y");
    assert(has_zero_nul_bytes(raw_sig));
    assert(!contains_bytes(raw_sig, "\nevent: evil"));
    assert(contains_bytes(raw_sig, "\ndata: signals event: evil\n"));
}

fn test_validation_predicates_reject_hostile_names() {
    // Attribute names: reject empty, whitespace, solidus `/`, controls, quotes, backtick, `&`, non-ASCII
    let bad_attrs = [
        "",
        "class onclick=alert(1)",
        "x/onclick",
        "a\"b",
        "a'b",
        "a>b",
        "a<b",
        "a=b",
        "a`b",
        "a&b",
        "a\x00b",
        "a\tb",
        "a\nb",
        "a\rb",
        "a\x0Cb",
        "a\x0Bb",
        "a\x1Fb",
        "a\x7Fb",
        "a\xC2\x85b",
    ];
    for ba in bad_attrs {
        assert(!quill::is_safe_attr_name(ba));
    }
    assert(quill::is_safe_attr_name("data-on:click.prevent"));
    assert(quill::is_safe_attr_name("aria-label"));
    assert(quill::is_safe_attr_name("xlink:href"));

    // Tag names (WHATWG §13.2.5.6): must start with ASCII letter, only `[A-Za-z0-9:\-]`
    let bad_tags = [
        "",
        "123",
        "-foo",
        ".bar",
        ":baz",
        "div/x",
        "div>x",
        "div onclick=1",
        "div\x00",
        "div_x",
        "div.x",
    ];
    for bt in bad_tags {
        assert(!quill::is_safe_tag_name(bt));
    }
    assert(quill::is_safe_tag_name("div"));
    assert(quill::is_safe_tag_name("h1"));
    assert(quill::is_safe_tag_name("my-widget"));
    assert(quill::is_safe_tag_name("svg:path"));

    // Datastar event names
    assert(!quill::is_safe_ds_event(""));
    assert(!quill::is_safe_ds_event("click\" onload=\"alert(1)"));
    assert(!quill::is_safe_ds_event("click:evil"));
    assert(!quill::is_safe_ds_event("click/evil"));
    assert(!quill::is_safe_ds_event("click\n"));
    assert(!quill::is_safe_ds_event("click\t"));
    assert(!quill::is_safe_ds_event("click\x00"));
    assert(quill::is_safe_ds_event("submit__prevent"));
    assert(quill::is_safe_ds_event("keydown.window"));

    // Datastar signal names
    assert(!quill::is_safe_ds_signal_name(""));
    assert(!quill::is_safe_ds_signal_name("a\" onclick=\"alert(1)"));
    assert(!quill::is_safe_ds_signal_name("a/b"));
    assert(!quill::is_safe_ds_signal_name("a b"));
    assert(!quill::is_safe_ds_signal_name("a\x00b"));
    assert(quill::is_safe_ds_signal_name("form.email_addr"));

    // SSE header values
    assert(!quill::is_safe_sse_header("#id\nevent: evil"));
    assert(!quill::is_safe_sse_header("#id\r\n"));
    assert(!quill::is_safe_sse_header("#id\x00"));
    assert(quill::is_safe_sse_header("#ledger-rows"));

    // Datastar v1.0.0-RC.1+ element patch modes
    let valid_modes = ["outer", "inner", "replace", "prepend", "append", "before", "after", "remove"];
    for m in valid_modes {
        assert(quill::is_safe_ds_patch_mode(m));
    }
    let bad_modes = ["", "morph", "outer\nevent: evil", "inner\r", "delete", "OUTER", "outer "];
    for bm in bad_modes {
        assert(!quill::is_safe_ds_patch_mode(bm));
    }
}

fn main() {
    test_owasp_html_body_and_attr_breakouts();
    test_adversarial_url_schemes();
    test_every_position_url_control_injection();
    test_rcdata_element_breakouts();
    test_adversarial_json_in_attr_and_ds_signals();
    test_adversarial_sse_framing_injection();
    test_validation_predicates_reject_hostile_names();
    print("QUILL_XSS_ADVERSARIAL_PASS");
}

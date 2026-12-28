// quill_test.goose — Comprehensive TDD unit test suite for `quill` and `quill.ds`.

import quill from "..";
import quill.ds;

enum LedgerStatus {
    Pending,
    Posted { amount_cents: i64, memo: u8[varint] },
    Flagged { reason: u8[varint] },
}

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

// Pure render helper used for `goose check --claims-json` purity verification.
fn pure_render_card(out: u8[>..]&, title_text: const u8[:], href_url: const u8[:], count: i64) {
    quill::render(out) { h =>
        h.section() {
            h.class_attr("card");
            h.id_attr("summary");
            h.h2() { h.text(title_text); }
            h.p() {
                h.text("Items: ");
                h.text_i64(count);
            }
            h.a() {
                h.href_safe(href_url);
                h.text("View");
            }
        }
    }
}

fn test_nested_trailing_blocks_and_elements() {
    var out: u8[>..] = [];
    quill::document(out) { h =>
        h.html() {
            h.attr("lang", "en");
            h.head() {
                h.meta() { h.attr("charset", "utf-8"); }
                h.link() {
                    h.attr("rel", "stylesheet");
                    h.href_safe("/app.css");
                }
                h.title() { h.text("Gander & Quill"); }
            }
            h.body() {
                h.header() {
                    h.nav() {
                        h.a() {
                            h.href_safe("/home");
                            h.text("Home");
                        }
                    }
                }
                h.main_el() {
                    h.section() {
                        h.h1() { h.text("Heading 1"); }
                        h.h2() { h.text("Heading 2"); }
                        h.h3() { h.text("Heading 3"); }
                        h.p() {
                            h.span() { h.text("Inline"); }
                            h.br();
                            h.text("Line 2");
                        }
                        h.hr();
                        h.ul() {
                            h.li() { h.text("A"); }
                        }
                        h.ol() {
                            h.li() { h.text("1"); }
                        }
                        h.table() {
                            h.thead() {
                                h.tr() { h.th() { h.text("Col"); } }
                            }
                            h.tbody() {
                                h.tr() { h.td() { h.text("Val"); } }
                            }
                        }
                        h.form() {
                            h.action_safe("/submit");
                            h.label() {
                                h.for_attr("email");
                                h.text("Email");
                            }
                            h.input() {
                                h.id_attr("email");
                                h.name_attr("email");
                                h.type_attr("email");
                                h.value_attr("a@b.c");
                                h.placeholder_attr("you@example.com");
                                h.bool_attr("required");
                                h.bool_attr("disabled", false);
                            }
                            h.button() {
                                h.type_attr("submit");
                                h.text("Go");
                            }
                        }
                        h.template() {
                            h.div() { h.text("Tpl"); }
                        }
                    }
                }
            }
        }
    }

    let expected = "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"/app.css\"><title>Gander &amp; Quill</title></head><body><header><nav><a href=\"/home\">Home</a></nav></header><main><section><h1>Heading 1</h1><h2>Heading 2</h2><h3>Heading 3</h3><p><span>Inline</span><br>Line 2</p><hr><ul><li>A</li></ul><ol><li>1</li></ol><table><thead><tr><th>Col</th></tr></thead><tbody><tr><td>Val</td></tr></tbody></table><form action=\"/submit\"><label for=\"email\">Email</label><input id=\"email\" name=\"email\" type=\"email\" value=\"a@b.c\" placeholder=\"you@example.com\" required><button type=\"submit\">Go</button></form><template><div>Tpl</div></template></section></main></body></html>";
    assert(out[..] == expected);
}

fn test_void_elements_both_forms() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() {
            h.br();
            h.br() { h.class_attr("clear"); }
            h.hr();
            h.hr() { h.id_attr("sep"); }
            h.input();
            h.input() { h.type_attr("checkbox"); h.bool_attr("checked"); }
            h.meta() { h.name_attr("viewport"); h.attr("content", "width=device-width"); }
            h.link() { h.attr("rel", "icon"); h.href_safe("/favicon.ico"); }
        }
    }
    let expected = "<div><br><br class=\"clear\"><hr><hr id=\"sep\"><input><input type=\"checkbox\" checked><meta name=\"viewport\" content=\"width=device-width\"><link rel=\"icon\" href=\"/favicon.ico\"></div>";
    assert(out[..] == expected);
}

fn test_adt_match_rendering() {
    var entries: LedgerStatus..[>..] = [];
    entries.push(LedgerStatus.Pending);
    entries.push(LedgerStatus.Posted { amount_cents: 50000, memo: "Retainer & <Fee>" });
    entries.push(LedgerStatus.Flagged { reason: "Needs \"review\"" });

    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.ul() {
            h.class_attr("ledger");
            for entry in entries {
                h.li() {
                    match entry {
                        Pending => {
                            h.span() {
                                h.class_attr("badge-pending");
                                h.text("Pending");
                            }
                        },
                        Posted p => {
                            h.span() {
                                h.class_attr("badge-posted");
                                h.text_i64(p.amount_cents);
                                h.text(" - ");
                                h.text(p.memo);
                            }
                        },
                        Flagged f => {
                            h.span() {
                                h.class_attr("badge-flagged");
                                h.text("Flagged: ");
                                h.text(f.reason);
                            }
                        },
                    }
                }
            }
        }
    }

    let expected = "<ul class=\"ledger\"><li><span class=\"badge-pending\">Pending</span></li><li><span class=\"badge-posted\">50000 - Retainer &amp; &lt;Fee&gt;</span></li><li><span class=\"badge-flagged\">Flagged: Needs &quot;review&quot;</span></li></ul>";
    assert(out[..] == expected);
}

fn test_escaping_and_raw_html_unsafe() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() {
            h.attr("data-note", "a & b < c > d \"e\" 'f'");
            h.attr_i64("data-index", -42);
            h.text("");
            h.text("1 < 2 & 3 > 0 \"hi\" 'bye' — café 🚀");
            h.text_u64(999);
            h.raw_html_unsafe("<b>trusted</b>");
        }
    }
    let expected = "<div data-note=\"a &amp; b &lt; c &gt; d &quot;e&quot; &#x27;f&#x27;\" data-index=\"-42\">1 &lt; 2 &amp; 3 &gt; 0 &quot;hi&quot; &#x27;bye&#x27; — café 🚀999<b>trusted</b></div>";
    assert(out[..] == expected);
}

fn test_write_json_in_attr_edge_cases() {
    var out: u8[>..] = [];
    // Test all special chars, controls, U+2028, U+2029, and nearby UTF-8 U+2014 (em-dash).
    let payload = "<script>'\"&\\\x08\t\n\x0C\r\x00\x01\x1F\x7F\xE2\x80\xA8\xE2\x80\xA9\xE2\x80\x94";
    quill::write_json_in_attr(out, payload);
    let expected = "\\u003cscript\\u003e\\u0027\\u0022\\u0026\\\\\\b\\t\\n\\f\\r\\u0000\\u0001\\u001f\\u007f\\u2028\\u2029\xE2\x80\x94";
    assert(out[..] == expected);

    // Ensure zero raw attribute-breaking bytes appear in output.
    for b in out {
        assert(b != '<' && b != '>' && b != '&' && b != '\'' && b != '"' && b >= 0x20 && b != 0x7F);
    }
}

fn test_datastar_helpers_and_signals() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() {
            h.ds_signals() { s =>
                s.field_str("user", "O'Reilly <admin>");
                s.field_i64("count", 42);
                s.field_u64("lsn", 1000);
                s.field_f64("ratio", 1.5);
                s.field_f64("bad_nan", 0.0 / 0.0);
                s.field_f64("bad_inf", 1.0 / 0.0);
                s.field_bool("open", true);
                s.field_bool("archived", false);
                s.field_null("err");
                s.field_obj("meta") { m =>
                    m.field_str("tenant", "t1");
                }
            }
            h.ds_show("$open && !$archived");
            h.input() {
                h.ds_bind("user");
            }
            h.button() {
                h.ds_on_click("@post('/api/save')");
                h.ds_on("keydown.window", "evt.key === 'Enter'");
                h.ds_indicator("saving");
                h.span() {
                    h.ds_text("$count");
                }
            }
        }
    }

    let expected = "<div data-signals='{\"user\":\"O\\u0027Reilly \\u003cadmin\\u003e\",\"count\":42,\"lsn\":1000,\"ratio\":1.5,\"bad_nan\":null,\"bad_inf\":null,\"open\":true,\"archived\":false,\"err\":null,\"meta\":{\"tenant\":\"t1\"}}' data-show=\"$open &amp;&amp; !$archived\"><input data-bind=\"user\"><button data-on:click=\"@post(&#x27;/api/save&#x27;)\" data-on:keydown.window=\"evt.key === &#x27;Enter&#x27;\" data-indicator=\"saving\"><span data-text=\"$count\"></span></button></div>";
    assert(out[..] == expected);

    // Single-signal shorthand & pre-serialized JSON helper
    var out2: u8[>..] = [];
    quill::render(out2) { h =>
        h.div() {
            h.ds_signals("q", "a'b\"<c>");
        }
        h.div() {
            h.ds_signals_json("{\"k\":\"v\"}");
        }
    }
    let expected2 = "<div data-signals='{\"q\":\"a\\u0027b\\u0022\\u003cc\\u003e\"}'></div><div data-signals=\"{&quot;k&quot;:&quot;v&quot;}\"></div>";
    assert(out2[..] == expected2);
}

fn test_sse_merge_fragment_framing() {
    // 1. Single-line fragment without selector/id
    var sse1: u8[>..] = [];
    quill::write_sse_merge_fragment(sse1, "<div id=\"x\">ok</div>");
    assert(sse1[..] == "event: datastar-merge-fragments\ndata: fragments <div id=\"x\">ok</div>\n\n");

    // 2. Multi-line fragment with LF, CRLF, and bare CR + selector + event_id
    var sse2: u8[>..] = [];
    quill::write_sse_merge_fragment(sse2, "<div>\n  <span>a</span>\r\n  <span>b</span>\r</div>", "#target", "lsn-42");
    let expected2 = "event: datastar-merge-fragments\nid: lsn-42\ndata: selector #target\ndata: fragments <div>\ndata: fragments   <span>a</span>\ndata: fragments   <span>b</span>\ndata: fragments </div>\n\n";
    assert(sse2[..] == expected2);

    // 3. Empty fragment
    var sse3: u8[>..] = [];
    quill::write_sse_merge_fragment(sse3, "");
    assert(sse3[..] == "event: datastar-merge-fragments\ndata: fragments \n\n");

    // 4. Trailing-block convenience helper
    var sse4: u8[>..] = [];
    quill::write_sse_merge_fragment_with(sse4, "#list", "evt-9") { h =>
        h.div() {
            h.id_attr("list");
            h.text("Line 1\nLine 2");
        }
    }
    let expected4 = "event: datastar-merge-fragments\nid: evt-9\ndata: selector #list\ndata: fragments <div id=\"list\">Line 1\ndata: fragments Line 2</div>\n\n";
    assert(sse4[..] == expected4);
}

fn test_zero_alloc_scratch_reuse_loop() {
    var scratch: u8[>..] = [];
    for i in 200 {
        scratch.clear();
        pure_render_card(scratch, "Matter <A & B>", "https://gander.local/m/1", i);
        assert(contains_bytes(scratch, "Matter &lt;A &amp; B&gt;"));
        assert(contains_bytes(scratch, "href=\"https://gander.local/m/1\""));
    }
}

fn main() {
    test_nested_trailing_blocks_and_elements();
    test_void_elements_both_forms();
    test_adt_match_rendering();
    test_escaping_and_raw_html_unsafe();
    test_write_json_in_attr_edge_cases();
    test_datastar_helpers_and_signals();
    test_sse_merge_fragment_framing();
    test_zero_alloc_scratch_reuse_loop();
    print("QUILL_UNIT_TESTS_PASS");
}

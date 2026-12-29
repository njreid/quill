// quill_test.goose — Comprehensive TDD unit test suite for `quill` and `quill.ds`.

import os;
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

fn test_sse_patch_elements_and_signals_framing() {
    // 1. Single-line elements without selector/id/mode
    var sse1: u8[>..] = [];
    quill::write_sse_patch_elements(sse1, "<div id=\"x\">ok</div>");
    assert(sse1[..] == "event: datastar-patch-elements\ndata: elements <div id=\"x\">ok</div>\n\n");

    // 2. Multi-line elements with LF, CRLF, and bare CR + selector + event_id + default mode ("outer" omitted)
    var sse2: u8[>..] = [];
    quill::write_sse_patch_elements(sse2, "<div>\n  <span>a</span>\r\n  <span>b</span>\r</div>", "#target", "lsn-42", "outer");
    let expected2 = "event: datastar-patch-elements\nid: lsn-42\ndata: selector #target\ndata: elements <div>\ndata: elements   <span>a</span>\ndata: elements   <span>b</span>\ndata: elements </div>\n\n";
    assert(sse2[..] == expected2);

    // 3. Empty elements (default mode) vs remove mode
    var sse3: u8[>..] = [];
    quill::write_sse_patch_elements(sse3, "");
    assert(sse3[..] == "event: datastar-patch-elements\ndata: elements \n\n");

    var sse_rem: u8[>..] = [];
    quill::write_sse_patch_elements(sse_rem, "", "#stale", "evt-rm", "remove");
    assert(sse_rem[..] == "event: datastar-patch-elements\nid: evt-rm\ndata: selector #stale\ndata: mode remove\n\n");

    // 4. Trailing-block convenience helper with explicit non-default mode
    var sse4: u8[>..] = [];
    quill::write_sse_patch_elements_with(sse4, "#list", "evt-9", "append") { h =>
        h.div() {
            h.id_attr("list");
            h.text("Line 1\nLine 2");
        }
    }
    let expected4 = "event: datastar-patch-elements\nid: evt-9\ndata: selector #list\ndata: mode append\ndata: elements <div id=\"list\">Line 1\ndata: elements Line 2</div>\n\n";
    assert(sse4[..] == expected4);

    // 5. All non-default patch modes emit `data: mode <m>`
    let non_default_modes = ["inner", "replace", "prepend", "append", "before", "after"];
    for m in non_default_modes {
        var sm: u8[>..] = [];
        quill::write_sse_patch_elements(sm, "<p>x</p>", "#t", "", m);
        assert(contains_bytes(sm, "event: datastar-patch-elements\n"));
        assert(contains_bytes(sm, "data: selector #t\n"));
        assert(contains_bytes(sm, "data: mode "));
        assert(contains_bytes(sm, m));
        assert(contains_bytes(sm, "\ndata: elements <p>x</p>\n\n"));
    }

    // 6. Patch signals (structured builder, default & onlyIfMissing + event_id)
    var sig1: u8[>..] = [];
    quill::write_sse_patch_signals(sig1) { s =>
        s.field_str("status", "ready");
        s.field_i64("count", 3);
    };
    assert(sig1[..] == "event: datastar-patch-signals\ndata: signals {\"status\":\"ready\",\"count\":3}\n\n");

    var sig2: u8[>..] = [];
    quill::write_sse_patch_signals(sig2, true, "sig-7") { s =>
        s.field_bool("initialized", true);
        s.field_str("note", "a\n<script>");
    };
    let expected_sig2 = "event: datastar-patch-signals\nid: sig-7\ndata: onlyIfMissing true\ndata: signals {\"initialized\":true,\"note\":\"a\\n\\u003cscript\\u003e\"}\n\n";
    assert(sig2[..] == expected_sig2);

    // 7. Patch signals (pre-serialized JSON & empty JSON fallback)
    var sig3: u8[>..] = [];
    quill::write_sse_patch_signals_json(sig3, "{\"a\":1}\n{\"b\":2}", false, "sig-8");
    let expected_sig3 = "event: datastar-patch-signals\nid: sig-8\ndata: signals {\"a\":1}\ndata: signals {\"b\":2}\n\n";
    assert(sig3[..] == expected_sig3);

    var sig4: u8[>..] = [];
    quill::write_sse_patch_signals_json(sig4, "");
    assert(sig4[..] == "event: datastar-patch-signals\ndata: signals {}\n\n");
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

fn count_occurrences(haystack: const u8[:], needle: const u8[:]) -> i64 {
    if needle.len == 0 || needle.len > haystack.len { return 0; }
    var total: i64 = 0;
    let limit = haystack.len - needle.len + 1;
    var i: i64 = 0;
    while i < limit {
        if haystack[i..i + needle.len] == needle {
            total += 1;
            i += needle.len;
        } else {
            i += 1;
        }
    }
    return total;
}

recursive fn render_nested_level(h: quill::Html&, depth: i64, max_depth: i64) {
    h.div() {
        h.attr_i64("data-depth", depth);
        h.class_attr("lvl");
        h.bool_attr("data-even", (depth % 2) == 0);
        h.text("L");
        h.text_i64(depth);
        if depth < max_depth {
            render_nested_level(h, depth + 1, max_depth);
        } else {
            h.span() {
                h.id_attr("leaf");
                h.text("<leaf & \"core\">");
            };
            h.br();
            h.input() {
                h.type_attr("hidden");
                h.name_attr("depth");
                h.attr_i64("value", depth);
            };
        }
        h.text("/L");
        h.text_i64(depth);
    };
}

fn test_deeply_nested_64_levels_recursive() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        render_nested_level(h, 1, 64);
    };

    assert(count_occurrences(out, "<div ") == 64);
    assert(count_occurrences(out, "</div>") == 64);
    assert(count_occurrences(out, " data-even>") == 32);
    assert(contains_bytes(out, "<div data-depth=\"1\" class=\"lvl\">L1<div data-depth=\"2\" class=\"lvl\" data-even>L2"));
    assert(contains_bytes(out, "<div data-depth=\"64\" class=\"lvl\" data-even>L64<span id=\"leaf\">&lt;leaf &amp; &quot;core&quot;&gt;</span><br><input type=\"hidden\" name=\"depth\" value=\"64\">/L64</div>/L63</div>"));
    assert(contains_bytes(out, "/L2</div>/L1</div>"));
    assert(!contains_bytes(out, "<<"));
    assert(!contains_bytes(out, ">>"));
}

fn test_deep_heterogeneous_document_and_empty_void_boundaries() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.main_el() {
            h.id_attr("app");
            h.section() {
                h.class_attr("outer");
                h.div() {}; // empty with no attrs
                h.div() { h.class_attr("empty-with-attr"); }; // empty with attr only
                h.form() {
                    h.action_safe("/save?a=1&b=2");
                    h.table() {
                        h.tbody() {
                            h.tr() {
                                h.td() {
                                    h.ul() {
                                        h.li() {
                                            h.a() {
                                                h.href_safe("/items/10");
                                                h.span() {
                                                    h.text("Row ");
                                                    h.text_i64(10);
                                                };
                                            };
                                            h.br();
                                            h.hr() { h.class_attr("thin"); };
                                            h.input() {
                                                h.type_attr("text");
                                                h.value_attr("a\"b");
                                                h.bool_attr("readonly", true);
                                                h.bool_attr("disabled", false);
                                            };
                                            h.raw_html_unsafe("<em>ok</em>");
                                            h.text(" tail ");
                                            h.text_u64(42);
                                        };
                                    };
                                };
                            };
                        };
                    };
                };
            };
        };
    };

    let expected = "<main id=\"app\"><section class=\"outer\"><div></div><div class=\"empty-with-attr\"></div><form action=\"/save?a=1&amp;b=2\"><table><tbody><tr><td><ul><li><a href=\"/items/10\"><span>Row 10</span></a><br><hr class=\"thin\"><input type=\"text\" value=\"a&quot;b\" readonly><em>ok</em> tail 42</li></ul></td></tr></tbody></table></form></section></main>";
    assert(out[..] == expected);
}

fn test_complicated_attributes_and_names() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() {
            h.id_attr("widget-1");
            h.class_attr("btn btn--primary active");
            h.role_attr("combobox");
            h.attr("aria-labelledby", "lbl-1 lbl-2");
            h.attr("aria-expanded", "false");
            h.attr("data-empty", "");
            h.attr("data-spaces", "  lead & trail  ");
            h.attr("data-multiline", "line1\n\tline2");
            h.attr("data-utf8", "日本語 — café 🚀");
            h.attr("xml:lang", "en-US");
            h.attr("data-x_y.z:1", "ok");
            h.attr_i64("data-zero", 0);
            h.attr_i64("data-neg", -1);
            h.attr_i64("data-i64-max", 9223372036854775807);
            h.attr_i64("data-i64-min", -9223372036854775807 - 1);
            h.bool_attr("hidden", false);
            h.bool_attr("data-flag", true);
            h.bool_attr("inert", false);
            h.attr("title", "a&b\"c'd<e>f");
            h.text("body");
        };
    };

    let expected = "<div id=\"widget-1\" class=\"btn btn--primary active\" role=\"combobox\" aria-labelledby=\"lbl-1 lbl-2\" aria-expanded=\"false\" data-empty=\"\" data-spaces=\"  lead &amp; trail  \" data-multiline=\"line1\n\tline2\" data-utf8=\"日本語 — café 🚀\" xml:lang=\"en-US\" data-x_y.z:1=\"ok\" data-zero=\"0\" data-neg=\"-1\" data-i64-max=\"9223372036854775807\" data-i64-min=\"-9223372036854775808\" data-flag title=\"a&amp;b&quot;c&#x27;d&lt;e&gt;f\">body</div>";
    assert(out[..] == expected);
}

fn test_complicated_nested_datastar_signals_and_events() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.section() {
            h.id_attr("panel");
            h.ds_signals() { s =>
                s.field_str("k\"'<>&", "v\"'<>&\n");
                s.field_i64("neg", -99);
                s.field_u64("big", 18446744073709551615);
                s.field_f64("neg_inf", -1.0 / 0.0);
                s.field_obj("empty_obj") { _ => };
                s.field_obj("lvl1") { l1 =>
                    l1.field_bool("active", true);
                    l1.field_obj("lvl2") { l2 =>
                        l2.field_null("note");
                        l2.field_obj("lvl3") { l3 =>
                            l3.field_str("deep", "</script>'\"");
                        };
                    };
                };
            };
            h.ds_on("keydown.window__debounce.200ms", "evt.key === 'Escape' && ($lvl1.active = false)");
            h.ds_on("input__throttle.100ms", "@get('/search')");
            h.ds_on_click("@post('/save')");
            h.ds_show("$lvl1.active");
            h.ds_text("$lvl1.lvl2.lvl3.deep");
            h.ds_bind("lvl1.active");
            h.ds_indicator("is_busy");
            h.span() { h.text("ready"); };
        };
    };

    let expected = "<section id=\"panel\" data-signals='{\"k\\u0022\\u0027\\u003c\\u003e\\u0026\":\"v\\u0022\\u0027\\u003c\\u003e\\u0026\\n\",\"neg\":-99,\"big\":18446744073709551615,\"neg_inf\":null,\"empty_obj\":{},\"lvl1\":{\"active\":true,\"lvl2\":{\"note\":null,\"lvl3\":{\"deep\":\"\\u003c/script\\u003e\\u0027\\u0022\"}}}}' data-on:keydown.window__debounce.200ms=\"evt.key === &#x27;Escape&#x27; &amp;&amp; ($lvl1.active = false)\" data-on:input__throttle.100ms=\"@get(&#x27;/search&#x27;)\" data-on:click=\"@post(&#x27;/save&#x27;)\" data-show=\"$lvl1.active\" data-text=\"$lvl1.lvl2.lvl3.deep\" data-bind=\"lvl1.active\" data-indicator=\"is_busy\"><span>ready</span></section>";
    assert(out[..] == expected);
}

fn test_url_attribute_edge_cases() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.a() { h.href_safe("/items/a:b?x=1&y=\"2\"#sec:3"); h.text("rel-colon"); };
        h.a() { h.href_safe("?next=javascript:alert(1)"); h.text("query-colon"); };
        h.a() { h.href_safe("#section:4"); h.text("frag-colon"); };
        h.a() { h.href_safe("mailto:user@example.com"); h.text("mail"); };
        h.a() { h.href_safe("tel:+1-555-0100"); h.text("tel"); };
        h.a() { h.href_safe("//cdn.example.com/a.js"); h.text("proto-rel"); };
        h.a() { h.href_safe(""); h.text("empty"); };
        h.a() { h.href_safe("  \t\nJaVa\r\nScRiPt:alert(1)"); h.text("blocked-js"); };
        h.void_elem("img") { h.src_safe("DATA:text/html;base64,PHNjcmlwdD4="); };
        h.form() { h.action_safe("VbScRiPt:msgbox(1)"); };
    };

    let expected = "<a href=\"/items/a:b?x=1&amp;y=&quot;2&quot;#sec:3\">rel-colon</a><a href=\"?next=javascript:alert(1)\">query-colon</a><a href=\"#section:4\">frag-colon</a><a href=\"mailto:user@example.com\">mail</a><a href=\"tel:+1-555-0100\">tel</a><a href=\"//cdn.example.com/a.js\">proto-rel</a><a href=\"\">empty</a><a href=\"#\">blocked-js</a><img src=\"\"><form action=\"#\"></form>";
    assert(out[..] == expected);
}

fn test_custom_elem_and_void_elem_nesting() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.elem("article") {
            h.class_attr("post");
            h.elem("details") {
                h.bool_attr("open");
                h.elem("summary") { h.text("More <info>"); };
                h.elem("my-widget") {
                    h.attr("data-mode", "compact");
                    h.void_elem("img") {
                        h.src_safe("https://cdn.example.com/pic.png?w=400&h=300");
                        h.attr("alt", "Pic & \"Caption\"");
                        h.attr("loading", "lazy");
                    };
                    h.void_elem("wbr");
                    h.void_elem("source") {
                        h.src_safe("/media/clip.webp");
                        h.type_attr("image/webp");
                    };
                };
            };
        };
    };

    let expected = "<article class=\"post\"><details open><summary>More &lt;info&gt;</summary><my-widget data-mode=\"compact\"><img src=\"https://cdn.example.com/pic.png?w=400&amp;h=300\" alt=\"Pic &amp; &quot;Caption&quot;\" loading=\"lazy\"><wbr><source src=\"/media/clip.webp\" type=\"image/webp\"></my-widget></details></article>";
    assert(out[..] == expected);
}

fn test_tailwind_arbitrary_classes_and_double_escaping() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() {
            h.class_attr("[&_svg]:size-4 hover:bg-[#1a2b3c]/50 data-[state=open]:animate-in before:content-['*']");
            h.attr("data-already-escaped", "a&amp;b &lt;c&gt; &quot;d&quot;");
            h.text("Already escaped: &amp; &lt;script&gt; &#x27;");
        };
    };

    let expected = "<div class=\"[&amp;_svg]:size-4 hover:bg-[#1a2b3c]/50 data-[state=open]:animate-in before:content-[&#x27;*&#x27;]\" data-already-escaped=\"a&amp;amp;b &amp;lt;c&amp;gt; &amp;quot;d&amp;quot;\">Already escaped: &amp;amp; &amp;lt;script&amp;gt; &amp;#x27;</div>";
    assert(out[..] == expected);
}

fn render_toggle_classes(out: u8[>..]&, is_cupcake: bool, is_muffin: bool, has_title: bool) {
    quill::render(out) { h =>
        h.p() {
            h.classes() { c =>
                c.add("   "); // blank token ignored
                c.add_if("cupcake", is_cupcake);
                c.add("");    // empty token ignored
                c.add_if("muffin", is_muffin);
            };
            h.attr_if("title", "Sweet & <Good>", has_title);
            h.text("Testing!");
        };
    };
}

fn test_conditional_classes_and_optional_attrs_truth_table() {
    var out: u8[>..] = [];
    render_toggle_classes(out, true, true, true);
    assert(out[..] == "<p class=\"cupcake muffin\" title=\"Sweet &amp; &lt;Good&gt;\">Testing!</p>");

    out.clear();
    render_toggle_classes(out, false, true, false);
    assert(out[..] == "<p class=\"muffin\">Testing!</p>");

    out.clear();
    render_toggle_classes(out, true, false, false);
    assert(out[..] == "<p class=\"cupcake\">Testing!</p>");

    out.clear();
    render_toggle_classes(out, false, false, false);
    assert(out[..] == "<p>Testing!</p>");
}

// Multi-layer reusable component wrappers (inspired by gomponents' partyHat -> hat)
fn card_shell<F>(h: quill::Html&, card_id: const u8[:], extra_class: const u8[:]) {
    h.section() {
        h.id_attr(card_id);
        h.classes() { c =>
            c.add("card");
            c.add(extra_class);
        };
        F(h);
    };
}

fn titled_card<F>(h: quill::Html&, card_id: const u8[:], title_str: const u8[:], highlighted: bool) {
    let extra = if highlighted { "card-highlight" } else { "" };
    card_shell(h, card_id, extra) { inner =>
        inner.header() {
            inner.h2() { inner.text(title_str); };
        };
        inner.div() {
            inner.class_attr("card-body");
            F(inner);
        };
    };
}

fn test_component_composition_and_wrapper_forwarding() {
    var eval_count: i64 = 0;
    var out: u8[>..] = [];
    quill::render(out) { h =>
        titled_card(h, "c1", "A & B", true) { body =>
            eval_count += 1;
            body.p() { body.text("Inner body"); };
            titled_card(body, "c2", "Nested", false) { deep =>
                eval_count += 1;
                deep.span() { deep.text("Deep leaf"); };
            };
        };
    };

    assert(eval_count == 2);
    let expected = "<section id=\"c1\" class=\"card card-highlight\"><header><h2>A &amp; B</h2></header><div class=\"card-body\"><p>Inner body</p><section id=\"c2\" class=\"card\"><header><h2>Nested</h2></header><div class=\"card-body\"><span>Deep leaf</span></div></section></div></section>";
    assert(out[..] == expected);
}

fn test_fragments_empty_document_and_control_flow() {
    // Empty document (gomponents TestDoctype)
    var doc_empty: u8[>..] = [];
    quill::document(doc_empty) { _ => };
    assert(doc_empty[..] == "<!DOCTYPE html>");

    // Multi-root fragment with loose text, void elements, empty loops, and conditionals
    var empty_items: i64[>..] = [];
    var frag: u8[>..] = [];
    quill::render(frag) { h =>
        h.text("lead");
        h.br();
        h.div() {
            for x in empty_items {
                h.span() { h.text_i64(x); };
            }
            if false {
                h.p() { h.text("never"); };
            } else {
                h.span() { h.text("fallback"); };
            }
        };
        h.hr();
        h.text("tail");
    };
    assert(frag[..] == "lead<br><div><span>fallback</span></div><hr>tail");
}

fn test_exhaustive_all_builtin_elements_and_void_invariants() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.html() {};
        h.head() {};
        h.title() {};
        h.body() {};
        h.div() {};
        h.span() {};
        h.p() {};
        h.section() {};
        h.header() {};
        h.footer() {};
        h.main_el() {};
        h.nav() {};
        h.article() {};
        h.aside() {};
        h.h1() {};
        h.h2() {};
        h.h3() {};
        h.h4() {};
        h.h5() {};
        h.h6() {};
        h.ul() {};
        h.ol() {};
        h.li() {};
        h.table() {};
        h.thead() {};
        h.tbody() {};
        h.tfoot() {};
        h.tr() {};
        h.th() {};
        h.td() {};
        h.form() {};
        h.label() {};
        h.button() {};
        h.a() {};
        h.template() {};
        h.select() {};
        h.option() {};
        h.textarea() {};
        h.strong() {};
        h.em() {};
        h.code() {};
        h.pre() {};
        // All 13 standard HTML5 void elements MUST never emit closing tags
        h.area();
        h.base();
        h.br();
        h.col();
        h.embed();
        h.hr();
        h.img() { h.src_safe("/x.png"); };
        h.input();
        h.link();
        h.meta();
        h.source();
        h.track();
        h.wbr();
    };

    let expected = "<html></html><head></head><title></title><body></body><div></div><span></span><p></p><section></section><header></header><footer></footer><main></main><nav></nav><article></article><aside></aside><h1></h1><h2></h2><h3></h3><h4></h4><h5></h5><h6></h6><ul></ul><ol></ol><li></li><table></table><thead></thead><tbody></tbody><tfoot></tfoot><tr></tr><th></th><td></td><form></form><label></label><button></button><a></a><template></template><select></select><option></option><textarea></textarea><strong></strong><em></em><code></code><pre></pre><area><base><br><col><embed><hr><img src=\"/x.png\"><input><link><meta><source><track><wbr>";
    assert(out[..] == expected);
    let void_closing = [
        "</area>", "</base>", "</br>", "</col>", "</embed>", "</hr>",
        "</img>", "</input>", "</link>", "</meta>", "</source>", "</track>", "</wbr>",
    ];
    for tag in void_closing {
        assert(!contains_bytes(out, tag));
    }
}

fn test_writer_direct_and_incremental_append() {
    var out: u8[>..] = [];
    out.append("PREFIX:");
    var w = quill::writer(out);
    w.span() {
        w.id_attr("direct");
        w.text("one");
    };
    w.close_open_tag();

    quill::render(out) { h =>
        h.span() { h.text("two"); };
    };
    quill::render(out) { h =>
        h.span() { h.text("three"); };
    };

    assert(out[..] == "PREFIX:<span id=\"direct\">one</span><span>two</span><span>three</span>");
}

fn test_first_child_close_open_tag_transitions() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() { h.id_attr("a"); h.text_i64(-42); };
        h.div() { h.id_attr("b"); h.text_u64(42); };
        h.div() { h.id_attr("c"); h.raw_html_unsafe("<b>raw</b>"); };
        h.div() { h.id_attr("d"); h.comment("note"); };
        h.div() { h.id_attr("e"); h.br(); };
        h.div() { h.id_attr("f"); h.void_elem("hr") { h.class_attr("sep"); }; };
    };
    let expected = "<div id=\"a\">-42</div><div id=\"b\">42</div><div id=\"c\"><b>raw</b></div><div id=\"d\"><!-- note --></div><div id=\"e\"><br></div><div id=\"f\"><hr class=\"sep\"></div>";
    assert(out[..] == expected);
}

fn test_numeric_extremes_text_and_attr() {
    let min_i64: i64 = -9223372036854775807 - 1;
    let max_i64: i64 = 9223372036854775807;
    let max_u64: u64 = 18446744073709551615;
    let zero_u64: u64 = 0;

    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() {
            h.attr_i64("data-zero", 0);
            h.attr_i64("data-neg1", -1);
            h.attr_i64("data-imin", min_i64);
            h.attr_i64("data-imax", max_i64);
            h.attr_u64("data-uzero", zero_u64);
            h.attr_u64("data-umax", max_u64);
            h.text_i64(0);
            h.text(",");
            h.text_i64(-1);
            h.text(",");
            h.text_i64(min_i64);
            h.text(",");
            h.text_i64(max_i64);
            h.text(",");
            h.text_u64(zero_u64);
            h.text(",");
            h.text_u64(max_u64);
        };
    };

    let expected = "<div data-zero=\"0\" data-neg1=\"-1\" data-imin=\"-9223372036854775808\" data-imax=\"9223372036854775807\" data-uzero=\"0\" data-umax=\"18446744073709551615\">0,-1,-9223372036854775808,9223372036854775807,0,18446744073709551615</div>";
    assert(out[..] == expected);
}

fn test_html5_comment_escaping_and_breakouts() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.comment("normal comment");
        h.comment("break --> <script>alert(1)</script>");
        h.comment("bang --!> breakout");
        h.comment("nested <!-- open --> close");
        h.comment(">leading-gt");
        h.comment("->leading-arrow");
        h.comment("trailing-");
        h.comment("a\x00b---c");
    };

    let expected = "<!-- normal comment --><!-- break - -&gt; <script&gt;alert(1)</script&gt; --><!-- bang - -!&gt; breakout --><!-- nested <!- - open - -&gt; close --><!-- &gt;leading-gt --><!-- -&gt;leading-arrow --><!-- trailing- --><!-- a\xEF\xBF\xBDb- - -c -->";
    assert(out[..] == expected);
    // Count comment open/close delimiters: exactly 8 pairs, zero premature `-->` or `--!>`
    assert(!contains_bytes(out, "--!>"));
    assert(!contains_bytes(out, "\x00"));
}

fn test_url_attr_safe_and_formaction_safe() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.elem("video") {
            h.url_attr_safe("poster", "https://cdn.example.com/p.jpg?a=1&b=2", "");
        };
        h.elem("video") {
            h.url_attr_safe("poster", "javascript:alert(1)", "");
        };
        h.elem("blockquote") {
            h.url_attr_safe("cite", "https://example.org/ref");
        };
        h.elem("object") {
            h.url_attr_safe("data", "data:text/html,<script>alert(1)</script>", "/safe-fallback");
        };
        h.elem("svg") {
            h.elem("a") {
                h.url_attr_safe("xlink:href", "file:///etc/passwd");
            };
        };
        h.button() {
            h.formaction_safe("/submit?ok=1");
            h.text("Save");
        };
        h.button() {
            h.formaction_safe("javascript:alert(1)");
            h.text("Blocked");
        };
    };

    let expected = "<video poster=\"https://cdn.example.com/p.jpg?a=1&amp;b=2\"></video><video poster=\"\"></video><blockquote cite=\"https://example.org/ref\"></blockquote><object data=\"/safe-fallback\"></object><svg><a xlink:href=\"#\"></a></svg><button formaction=\"/submit?ok=1\">Save</button><button formaction=\"#\">Blocked</button>";
    assert(out[..] == expected);
}

fn test_json_script_and_empty_ds_signals() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() {
            h.ds_signals() { _ => };
        };
        h.json_script("boot-state", "nonce-abc&123") { s =>
            s.field_str("evil", "</script><script>alert(1)</script><!--");
            s.field_str("seps", "a\xE2\x80\xA8b\xE2\x80\xA9c");
            s.field_i64("v", 7);
        };
        h.json_script() { _ => };
    };

    let expected = "<div data-signals='{}'></div><script type=\"application/json\" id=\"boot-state\" nonce=\"nonce-abc&amp;123\">{\"evil\":\"\\u003c/script\\u003e\\u003cscript\\u003ealert(1)\\u003c/script\\u003e\\u003c!--\",\"seps\":\"a\\u2028b\\u2029c\",\"v\":7}</script><script type=\"application/json\">{}</script>";
    assert(out[..] == expected);
}

fn test_classes_trimming_and_sse_newline_edges() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() {
            h.classes() { c =>
                c.add("  \t\n\r\x0Cfoo\r\n\t  ");
                c.add(" \t\x0C ");
                c.add("bar\x00baz");
            };
        };
    };
    assert(out[..] == "<div class=\"foo bar\xEF\xBF\xBDbaz\"></div>");

    // SSE newline edge cases: lone LF, lone CRLF, trailing LF, leading LF, double CRLF, NUL -> U+FFFD
    var sse: u8[>..] = [];
    quill::write_sse_patch_elements(sse, "\n");
    assert(sse[..] == "event: datastar-patch-elements\ndata: elements \n\n");

    sse.clear();
    quill::write_sse_patch_elements(sse, "\r\n");
    assert(sse[..] == "event: datastar-patch-elements\ndata: elements \n\n");

    sse.clear();
    quill::write_sse_patch_elements(sse, "a\n");
    assert(sse[..] == "event: datastar-patch-elements\ndata: elements a\n\n");

    sse.clear();
    quill::write_sse_patch_elements(sse, "\na");
    assert(sse[..] == "event: datastar-patch-elements\ndata: elements \ndata: elements a\n\n");

    sse.clear();
    quill::write_sse_patch_elements(sse, "a\r\n\r\nb\x00c");
    assert(sse[..] == "event: datastar-patch-elements\ndata: elements a\ndata: elements \ndata: elements b\xEF\xBF\xBDc\n\n");
}

fn test_utf8_boundaries_truncated_sequences_and_64kb_stress() {
    var out: u8[>..] = [];

    // 1-byte specials, index 0 / index len-1, consecutive runs, and 2/3/4-byte UTF-8 flanking specials
    quill::write_escaped_text(out, "<");
    assert(out[..] == "&lt;");
    out.clear();
    quill::write_escaped_text(out, "<<<<>>>>&&&&\"\"\"\"''''");
    assert(out[..] == "&lt;&lt;&lt;&lt;&gt;&gt;&gt;&gt;&amp;&amp;&amp;&amp;&quot;&quot;&quot;&quot;&#x27;&#x27;&#x27;&#x27;");
    out.clear();
    quill::write_escaped_text(out, "<é>日\"🚀'&");
    assert(out[..] == "&lt;é&gt;日&quot;🚀&#x27;&amp;");

    // Truncated / near-miss UTF-8 at EOF in write_json_in_attr must NOT read OOB or corrupt bytes
    let near_misses = [
        "\xE2",
        "\xE2\x80",
        "\xE2\x80\xA7",
        "\xE2\x80\xAA",
        "\xE2\x81\xA8",
    ];
    for nm in near_misses {
        out.clear();
        quill::write_json_in_attr(out, nm);
        assert(out[..] == nm);
    }

    // 64 KiB no-escapes fast path
    var big_clean: u8[>..] = [];
    for i in 65536 {
        big_clean.push(('a' + (i % 26)) as u8);
    }
    out.clear();
    quill::write_escaped_text(out, big_clean[..]);
    assert(out.len == 65536);
    assert(out[..] == big_clean[..]);

    // 64 KiB all-escapes expansion (`<` -> `&lt;`, 4x = 262,144 bytes)
    var big_esc: u8[>..] = [];
    for _ in 65536 {
        big_esc.push('<');
    }
    out.clear();
    quill::write_escaped_text(out, big_esc[..]);
    assert(out.len == 65536 * 4);
    assert(out[..4] == "&lt;");
    assert(out[out.len - 4..] == "&lt;");
}

fn verify_escaped_html_invariants(escaped: const u8[:]) {
    let n = escaped.len;
    var i: i64 = 0;
    while i < n {
        let b = escaped[i];
        assert(b != '<' && b != '>' && b != '"' && b != '\'' && b != 0);
        if b == '&' {
            let ok = (i + 5 <= n && escaped[i..i + 5] == "&amp;")
                || (i + 4 <= n && escaped[i..i + 4] == "&lt;")
                || (i + 4 <= n && escaped[i..i + 4] == "&gt;")
                || (i + 6 <= n && escaped[i..i + 6] == "&quot;")
                || (i + 6 <= n && escaped[i..i + 6] == "&#x27;");
            assert(ok);
        }
        i += 1;
    }
}

fn verify_json_in_attr_invariants(escaped: const u8[:]) {
    let n = escaped.len;
    var i: i64 = 0;
    while i < n {
        let b = escaped[i];
        assert(b != '<' && b != '>' && b != '&' && b != '\'' && b != '"');
        assert(b >= 0x20 && b != 0x7F);
        if b == 0xE2 && i + 2 < n && escaped[i + 1] == 0x80 {
            assert(escaped[i + 2] != 0xA8 && escaped[i + 2] != 0xA9);
        }
        i += 1;
    }
}

fn test_deterministic_fuzz_escaping_invariants() {
    // Deterministic xorshift64* PRNG generating 2,000 adversarial strings biased toward
    // HTML specials, quotes, entities, control chars, NULs, backslashes, and U+2028/U+2029.
    const ALPHABET = "abcXYZ09 <>&\"'\\/\n\r\t\x00\x01\x08\x0C\x1F\x7F;=:@[]{}()";
    var rng: u64 = 0x9E3779B97F4A7C15;
    var raw: u8[>..] = [];
    var esc_html: u8[>..] = [];
    var esc_attr: u8[>..] = [];
    var esc_json: u8[>..] = [];

    for iter in 2000 {
        raw.clear();
        esc_html.clear();
        esc_attr.clear();
        esc_json.clear();

        rng ^= rng >> 12;
        rng ^= rng << 25;
        rng ^= rng >> 27;
        let slen = ((rng * 0x2545F4914F6CDD1D) % 64) as i64;

        for j in slen {
            rng ^= rng >> 12;
            rng ^= rng << 25;
            rng ^= rng >> 27;
            let pick = ((rng * 0x2545F4914F6CDD1D) % 48) as i64;
            if pick == 45 {
                raw.append("\xE2\x80\xA8");
            } else if pick == 46 {
                raw.append("\xE2\x80\xA9");
            } else if pick == 47 {
                raw.append("🚀");
            } else {
                raw.push(ALPHABET[pick % ALPHABET.len]);
            }
        }

        quill::write_escaped_text(esc_html, raw[..]);
        quill::write_escaped_attr(esc_attr, raw[..]);
        quill::write_json_in_attr(esc_json, raw[..]);

        verify_escaped_html_invariants(esc_html[..]);
        verify_escaped_html_invariants(esc_attr[..]);
        verify_json_in_attr_invariants(esc_json[..]);
    }
}

fn emit_json_roundtrip_fixture() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.div() {
            h.ds_signals() { s =>
                s.field_str("html", "<script>alert('xss' & \"hi\")</script>");
                s.field_str("ctrl", "a\x08b\tc\nd\x0Ce\rf\x01\x1F\x7F\\");
                s.field_str("seps", "line\xE2\x80\xA8para\xE2\x80\xA9dash\xE2\x80\x94");
                s.field_str("utf8", "日本語 — café 🚀");
                s.field_i64("neg", -9007199254740991);
                s.field_u64("pos", 9007199254740991);
                s.field_f64("pi", 3.14159);
                s.field_f64("zero", 0.0);
                s.field_f64("neg_zero", -0.0);
                s.field_f64("one", 1.0);
                s.field_f64("big_exp", 1e20);
                s.field_f64("tiny_exp", 1e-20);
                s.field_f64("neg_tiny", -1e-20);
                s.field_f64("nan_val", 0.0 / 0.0);
                s.field_bool("ok", true);
                s.field_null("none");
                s.field_obj("nested") { n =>
                    n.field_str("k\"'<>&", "v\"'<>&");
                };
            };
        };
    };
    print(out);
}

fn emit_json_script_fixture() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        h.json_script("state-1", "n0nce") { s =>
            s.field_str("breakout", "</script><script>alert(1)</script><!--");
            s.field_str("seps", "x\xE2\x80\xA8y\xE2\x80\xA9z");
            s.field_i64("count", 42);
        };
    };
    print(out);
}

fn append_hex(out: u8[>..]&, data: const u8[:]) {
    let hex = "0123456789abcdef";
    for b in data {
        out.push(hex[(b >> 4) & 0x0F]);
        out.push(hex[b & 0x0F]);
    }
}

fn emit_html5_parser_fuzz_fixture() {
    // Emit 200 fuzzed `<div data-v="...">...</div>` lines as `<hex_raw>\t<rendered_html>`
    // for external HTML5 parser DOM-equivalence verification (inspired by Phlex).
    // Avoid CR/LF in raw so each record fits on one TSV line while still testing tabs, NULs,
    // quotes, angle brackets, ampersands, entities, comments, and multi-byte UTF-8.
    const ALPHABET = "abcXYZ09 <>&\"'\\/\t\x00\x01\x08\x0C\x1F\x7F;=:@[]{}()!-";
    var rng: u64 = 0xD1B54A32D192ED03;
    var raw: u8[>..] = [];
    var line: u8[>..] = [];

    for _ in 200 {
        raw.clear();
        line.clear();

        rng ^= rng >> 12;
        rng ^= rng << 25;
        rng ^= rng >> 27;
        let slen = ((rng * 0x2545F4914F6CDD1D) % 48) as i64;

        for _ in slen {
            rng ^= rng >> 12;
            rng ^= rng << 25;
            rng ^= rng >> 27;
            let pick = ((rng * 0x2545F4914F6CDD1D) % 48) as i64;
            if pick == 45 {
                raw.append("<!--");
            } else if pick == 46 {
                raw.append("&amp;");
            } else if pick == 47 {
                raw.append("é🚀");
            } else {
                raw.push(ALPHABET[pick % ALPHABET.len]);
            }
        }

        append_hex(line, raw[..]);
        line.push('\t');
        quill::render(line) { h =>
            h.div() {
                h.attr("data-v", raw[..]);
                h.text(raw[..]);
            };
        };
        print(line);
    }
}

fn main() {
    let argv = args();
    if argv.len >= 2 && argv[1] == "--emit-json-roundtrip" {
        emit_json_roundtrip_fixture();
        return;
    }
    if argv.len >= 2 && argv[1] == "--emit-json-script" {
        emit_json_script_fixture();
        return;
    }
    if argv.len >= 2 && argv[1] == "--emit-html5-parser-fuzz" {
        emit_html5_parser_fuzz_fixture();
        return;
    }

    test_nested_trailing_blocks_and_elements();
    test_void_elements_both_forms();
    test_adt_match_rendering();
    test_escaping_and_raw_html_unsafe();
    test_write_json_in_attr_edge_cases();
    test_datastar_helpers_and_signals();
    test_sse_patch_elements_and_signals_framing();
    test_zero_alloc_scratch_reuse_loop();
    test_deeply_nested_64_levels_recursive();
    test_deep_heterogeneous_document_and_empty_void_boundaries();
    test_complicated_attributes_and_names();
    test_complicated_nested_datastar_signals_and_events();
    test_url_attribute_edge_cases();
    test_custom_elem_and_void_elem_nesting();
    test_tailwind_arbitrary_classes_and_double_escaping();
    test_conditional_classes_and_optional_attrs_truth_table();
    test_component_composition_and_wrapper_forwarding();
    test_fragments_empty_document_and_control_flow();
    test_exhaustive_all_builtin_elements_and_void_invariants();
    test_writer_direct_and_incremental_append();
    test_first_child_close_open_tag_transitions();
    test_numeric_extremes_text_and_attr();
    test_html5_comment_escaping_and_breakouts();
    test_url_attr_safe_and_formaction_safe();
    test_json_script_and_empty_ds_signals();
    test_classes_trimming_and_sse_newline_edges();
    test_utf8_boundaries_truncated_sequences_and_64kb_stress();
    test_deterministic_fuzz_escaping_invariants();
    print("QUILL_UNIT_TESTS_PASS");
}

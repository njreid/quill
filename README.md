# quill

**quill** is a zero-allocation, streaming HTML builder and [Datastar](https://data-star.dev/) helper library written in pure [Goose](https://github.com/aardappel/goose).

It leverages Goose's compile-time function values and trailing-block syntax to write escaped UTF-8 HTML directly into a caller-supplied `u8[>..]` scratch stack—with **zero heap allocation**, full native `goose check` type diagnostics, idiomatic `match` over Goose ADTs, and compile-time-verified purity (`goose check --claims-json`).

---

## Features

- **Zero heap allocations:** Renders directly into any `u8[>..]` buffer on a scope-freed Goose data stack. Reusing the buffer across requests is a single `.clear()` pointer reset.
- **No macros, no custom template compiler, no LSP glue:** Pure Goose code checked natively by `goose check` and `goose lsp`.
- **Safe by default:**
  - `text(...)` escapes `&`, `<`, `>`, `"`, `'`.
  - `attr(...)` validates attribute names and escapes values.
  - `href_safe(...)`, `src_safe(...)`, and `action_safe(...)` reject `javascript:`, `data:`, and `vbscript:` schemes (case-insensitive, stripping leading whitespace/control chars) and fall back to `"#"`.
  - `ds_signals` escapes JSON strings safely for HTML attributes (`write_json_in_attr`, escaping `<`, `>`, `&`, `'`, `"`, `\`, control chars, and U+2028/U+2029).
  - Raw HTML requires opting into `raw_html_unsafe(...)`.
- **First-class Datastar & SSE support (`quill.ds`):** Reactive attributes (`ds_on_click`, `ds_on`, `ds_show`, `ds_text`, `ds_bind`, `ds_indicator`, `ds_signals`) plus multi-line-safe `datastar-merge-fragments` SSE framing (`write_sse_merge_fragment_with`) and a standalone static-expression linter (`scripts/lint_static_ds.py`).
- **Pure & abort-free core primitives:** Verified via `goose check --claims-json` (`effects == []` across all library functions; core escaping/validation primitives proven `aborts == []`).

---

## Installation & Importing

Declare `quill` in your program's **root `.goose` file** using Goose's built-in package importer:

```goose
import quill from "njreid/quill@main";
// Optional: Datastar attributes & SSE merge-fragment helpers
import quill.ds;
```

For local development against a checkout beside your project:

```goose
import quill from "../quill";
import quill.ds;
```

Pin to a specific commit or release tag in production (`import quill from "njreid/quill@<commit-or-tag>";`). Because `quill` is 100% pure Goose with zero C dependencies, `goose run`, `goose build`, and `goose check` work out of the box.

---

## Quick Start: Complete HTML5 Page with ADTs

See [`examples/blog_page.goose`](examples/blog_page.goose) (run with `goose run examples/blog_page.goose`):

```goose
import quill from "njreid/quill@main";

enum PostStatus {
    Draft,
    Published { views: u64 },
    Archived { reason: u8[varint] },
}

struct Article {
    id: i64,
    title: u8[varint],
    url: u8[varint],
    summary: u8[varint],
    status: PostStatus..,
}

fn render_badge(h: quill::Html&, status: const PostStatus..&) {
    match status {
        Draft => {
            h.span() { h.class_attr("badge badge-draft"); h.text("Draft"); };
        },
        Published p => {
            h.span() {
                h.class_attr("badge badge-live");
                h.text("Published (");
                h.text_u64(p.views);
                h.text(" views)");
            };
        },
        Archived a => {
            h.span() {
                h.class_attr("badge badge-archived");
                h.text("Archived: ");
                h.text(a.reason[..]);
            };
        },
    }
}

fn render_page(out: u8[>..]&, site_title: const u8[:], articles: const Article[>..]&) {
    quill::document(out) { h =>
        h.html() {
            h.attr("lang", "en");
            h.head() {
                h.meta() { h.attr("charset", "utf-8"); };
                h.elem("title") { h.text(site_title); };
                h.link() {
                    h.attr("rel", "stylesheet");
                    h.href_safe("/static/app.css");
                };
            };
            h.body() {
                h.header() {
                    h.h1() { h.text(site_title); };
                    h.nav() {
                        h.a() { h.href_safe("/"); h.text("Home"); };
                        h.a() { h.href_safe("/rss.xml"); h.text("RSS"); };
                    };
                };
                h.main_el() {
                    h.id_attr("content");
                    h.ul() {
                        for a in articles {
                            h.li() {
                                h.attr_i64("data-article-id", a.id);
                                h.h2() {
                                    h.a() {
                                        h.href_safe(a.url[..]);
                                        h.text(a.title[..]);
                                    };
                                };
                                render_badge(h, a.status);
                                h.p() { h.text(a.summary[..]); };
                            };
                        }
                    };
                };
            };
        };
    };
}
```

---

## Complete Example: Datastar Reactive Component + SSE Merge Fragment

See [`examples/datastar_todo.goose`](examples/datastar_todo.goose) (run with `goose run examples/datastar_todo.goose`):

```goose
import quill from "njreid/quill@main";
import quill.ds;

struct TodoItem {
    id: i64,
    label: u8[varint],
    done: bool,
}

fn render_todo_sse(out: u8[>..]&, list_title: const u8[:], items: const TodoItem[>..]&, rev_id: const u8[:]) {
    quill::write_sse_merge_fragment_with(out, "#todo-app", rev_id) { h =>
        h.section() {
            h.id_attr("todo-app");
            // Dynamic data flows exclusively through ds_signals (escaped with write_json_in_attr)
            h.ds_signals() { s =>
                s.field_str("listTitle", list_title);
                s.field_str("draft", "");
                s.field_i64("totalCount", items.len);
                s.field_bool("showCompleted", true);
            };

            h.h2() { h.text(list_title); };

            h.form() {
                h.ds_on("submit__prevent", "@post('/todos')");
                h.input() {
                    h.type_attr("text");
                    h.name_attr("draft");
                    h.placeholder_attr("Add a task...");
                    h.ds_bind("draft");
                };
                h.button() { h.type_attr("submit"); h.text("Add"); };
            };

            h.p() {
                h.text("Total items: ");
                h.span() {
                    h.ds_text("$totalCount");
                    h.text_i64(items.len);
                };
            };

            h.ul() {
                for item in items {
                    h.li() {
                        h.attr_i64("data-todo-id", item.id);
                        if item.done {
                            h.ds_show("$showCompleted");
                            h.class_attr("done");
                        }
                        h.span() { h.text(item.label[..]); };
                    };
                }
            };

            h.button() {
                h.type_attr("button");
                h.ds_on_click("$showCompleted = !$showCompleted");
                h.text("Toggle Completed");
            };
        };
    };
}
```

---

## Usage Notes & Conventions

1. **Attributes must precede child nodes:** Inside an element's trailing block, call attributes (`class_attr`, `id_attr`, `attr`, `ds_*`) before emitting `text(...)` or child elements. The first child or text call automatically closes the opening `>` tag.
2. **HTML `<main>` is `h.main_el()`:** Goose drops any imported top-level `fn main` even inside a namespace, so `<main>` is provided as `h.main_el() { ... }` (or `h.elem("main") { ... }`).
3. **Buffer reuse pattern (zero allocations per request):**
   ```goose
   var scratch: u8[>..] = [];
   for req in requests {
       scratch.clear(); // O(1) stack reset
       quill::render(scratch) { h =>
           h.div() { h.text(req.title[..]); };
       };
       send(scratch[..]);
   }
   ```
4. **Element reference:**
   - **Entrypoints:** `quill::render(out) { h => ... }`, `quill::document(out) { h => ... }` (prepends `<!DOCTYPE html>`), `quill::writer(out)`.
   - **Containers:** `html`, `head`, `body`, `div`, `span`, `p`, `section`, `header`, `main_el`, `nav`, `h1`, `h2`, `h3`, `ul`, `ol`, `li`, `table`, `thead`, `tbody`, `tr`, `th`, `td`, `form`, `label`, `button`, `a`, `template`, plus arbitrary `elem("tag")`.
   - **Void elements:** `input`, `br`, `hr`, `meta`, `link`, plus arbitrary `void_elem("tag")` (available both with and without a trailing attribute block).
   - **Attributes & content:** `attr`, `attr_i64`, `bool_attr`, `class_attr`, `id_attr`, `name_attr`, `type_attr`, `value_attr`, `placeholder_attr`, `role_attr`, `for_attr`, `href_safe`, `src_safe`, `action_safe`, `text`, `text_i64`, `text_u64`, `raw_html_unsafe`.
5. **Security S8 — Static-Only Datastar Expressions:**
   Datastar evaluates `data-on:*`, `data-show`, and `data-text` as JavaScript expressions—so HTML attribute escaping alone does **not** prevent XSS if user input is interpolated into them. Always pass compile-time string literals to `ds_on_click`, `ds_on`, `ds_show`, and `ds_text`, and pass all dynamic data through `ds_signals` (referenced via `$signalName`). Enforce this in CI with the bundled lexer-based linter:
   ```bash
   python3 scripts/lint_static_ds.py path/to/your_views.goose
   ```
6. **Custom Goose helpers:** When writing your own wrapper functions that forward trailing blocks in Goose, forward generic function parameters as trailing arguments (`quill::elem(h, "article", F)`), not angle-bracket type arguments.

---

## Running Tests & Verification

```bash
# Uses `goose` from PATH (or override with GOOSE_BIN=/path/to/goose)
./run_tests.sh
```

`run_tests.sh` verifies:
1. Security S8 linter unit suite (`tests/lint_test.py`) + lint check across library, examples, and tests (plus negative fixture rejection).
2. `goose run` (TinyCC) across unit tests, OWASP XSS adversarial suite, and both `examples/*.goose`.
3. `goose check --claims-json` static purity & abort-freedom verification.
4. Hardened Clang + LTO + CFI compilation (`PIE`, `Full RELRO`, `NX Stack`), zero-`malloc` render-path audit, and ASan + UBSan execution.

## License

MIT — see [LICENSE](LICENSE).

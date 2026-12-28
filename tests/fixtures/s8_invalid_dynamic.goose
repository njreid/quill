// Adversarial Negative Security S8 fixture: MUST be rejected by scripts/lint_static_ds.py.
// Every call below attempts to smuggle a dynamic expression into a Datastar reactive attribute.

import quill from "../..";
import quill.ds;

struct ActionSpec {
    expr: const u8[:],
}

fn build_action() -> const u8[:] {
    return "@get('/evil')";
}

fn render_unsafe(h: quill::Html&, untrusted: const u8[:], id: i64, spec: ActionSpec) {
    h.div() {
        // 1. Bare variable in ds_on_click
        h.ds_on_click(untrusted);
        // 2. Dynamic event name in ds_on
        h.ds_on(untrusted, "$open = true");
        // 3. Function call in ds_on expression
        h.ds_on("click", build_action());
        // 4. str(...) interpolation in ds_show
        h.ds_show(str("$id == ", id));
        // 5. Struct field in ds_text
        h.ds_text(spec.expr);
        // 6. Free-function form with variable
        quill::ds_on_click(h, untrusted);
        // 7. Conditional expression in ds_show
        h.ds_show(if id > 0 { "$a" } else { "$b" });
    }
}

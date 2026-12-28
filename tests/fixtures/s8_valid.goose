// Positive Security S8 fixture: all Datastar reactive expressions are compile-time string literals.

import quill from "../..";
import quill.ds;

fn render_toolbar(h: quill::Html&, user_name: const u8[:], count: i64) {
    h.div() {
        h.ds_signals() { s =>
            s.field_str("user", user_name);
            s.field_i64("count", count);
            s.field_bool("open", true);
        }
        h.ds_show("$open");
        h.span() {
            h.ds_text("$user");
        }
        h.button() {
            h.ds_on_click("@post('/api/increment')");
            h.ds_on("keydown.window", "evt.key === 'Escape' && ($open = false)");
            h.text("Increment");
        }
        h.span() {
            quill::ds_on_click(h, "$count++");
            quill::ds_on(h, "dblclick", "$count = 0");
            quill::ds_show(h, "$count >= 0");
            quill::ds_text(h, "$count");
        }
    }
}

fn main() {
    var out: u8[>..] = [];
    quill::render(out) { h =>
        render_toolbar(h, "Alice <admin>", 3);
    }
    assert(out.len > 0);
}

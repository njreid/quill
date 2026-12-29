// Complete standalone example: reactive Datastar v1.0.0-RC.1+ UI + SSE patch framing
// using `quill` and `quill.ds` with zero heap allocation and S8 static-expression safety.
//
// Run from the repo root:
//   goose run examples/datastar_todo.goose
// Lint for S8 static-expression compliance:
//   python3 scripts/lint_static_ds.py examples/datastar_todo.goose

import quill from "..";
import quill.ds;

struct TodoItem {
    id: i64,
    label: u8[varint],
    done: bool,
}

fn render_todo_sse(out: u8[>..]&, list_title: const u8[:], items: const TodoItem[>..]&, rev_id: const u8[:]) {
    quill::write_sse_patch_elements_with(out, "#todo-app", rev_id) { h =>
        h.section() {
            h.id_attr("todo-app");
            // Dynamic data flows strictly into Datastar via `ds_signals` (JSON-in-attribute escaped).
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
                h.button() {
                    h.type_attr("submit");
                    h.text("Add");
                };
            };

            h.p() {
                h.text("Total items: ");
                h.span() {
                    // S8 rule: expressions in ds_text / ds_show / ds_on_click are compile-time literals only.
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

fn main() {
    var items: TodoItem[>..] = [];
    items.push(TodoItem { id: 1, label: "Write Goose HTML builder", done: true });
    items.push(TodoItem { id: 2, label: "Escape \"quotes\" & </script> in signals", done: false });

    var sse_buf: u8[>..] = [];
    render_todo_sse(sse_buf, "Team Tasks — Q1", items, "rev-42");
    print(sse_buf);
}

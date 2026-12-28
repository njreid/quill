#!/usr/bin/env python3
"""Unit and adversarial tests for `scripts/lint_static_ds.py` (Security S8)."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

QUILL_ROOT = Path(__file__).resolve().parent.parent
LINTER_SCRIPT = QUILL_ROOT / "scripts" / "lint_static_ds.py"
sys.path.insert(0, str(QUILL_ROOT / "scripts"))

import lint_static_ds as linter  # noqa: E402


class PositiveStaticLiteralTests(unittest.TestCase):
    def test_valid_ufcs_calls(self) -> None:
        src = """
        import quill from "..";
        import quill.ds;
        fn render_btn(h: quill::Html&) {
            h.button() {
                h.ds_on_click("@post('/api/save')");
                h.ds_on("submit__prevent", "@post('/api/submit')");
                h.ds_show("$open && !$saving");
                h.ds_text("$count + ' items'");
                h.ds_bind("user_name");
                h.ds_indicator("saving");
                h.text("Save");
            }
        }
        """
        self.assertEqual(linter.lint_source(src, "valid_ufcs.goose"), [])

    def test_valid_free_and_namespaced_calls(self) -> None:
        src = """
        fn render_free(h: quill::Html&) {
            quill::ds_on_click(h, "$count++");
            quill::ds_on(h, "keydown.window", "evt.key === 'Escape' && ($open = false)");
            ds_show(h, "$visible");
            ds_text(h, "$label");
        }
        """
        self.assertEqual(linter.lint_source(src, "valid_free.goose"), [])

    def test_valid_raw_string_literals_and_multiline_calls(self) -> None:
        src = '''
        fn render_raw(h: quill::Html&) {
            h.ds_on_click("""@post('/api/items', {headers: {'X-Mode': "fast"}})""");
            h.ds_show(
                """
                $ready && $items.length > 0
                """
            );
            h.ds_on(
                "click",
                "$count += 1",
            );
        }
        '''
        self.assertEqual(linter.lint_source(src, "valid_raw.goose"), [])

    def test_ignores_comments_and_strings_and_nested_block_comments(self) -> None:
        src = """
        // h.ds_on_click(user_input);
        /* outer comment
           /* nested comment h.ds_show(evil_var) */
           still inside outer: h.ds_text(str("bad", x))
        */
        fn ok(h: quill::Html&) {
            h.text("h.ds_on_click(not_a_call)");
            let raw = \"\"\"h.ds_show(not_a_call_either)\"\"\";
            h.text(raw);
        }
        """
        self.assertEqual(linter.lint_source(src, "comments.goose"), [])

    def test_quill_own_library_files_are_clean(self) -> None:
        for fname in ("quill.goose", "ds.goose"):
            path = QUILL_ROOT / fname
            violations = linter.lint_source(path.read_text(encoding="utf-8"), str(path))
            self.assertEqual(violations, [], f"Expected {fname} to pass S8 lint cleanly")


class AdversarialNegativeTests(unittest.TestCase):
    def _assert_rejected(self, src: str, expected_func: str, count: int = 1) -> None:
        violations = linter.lint_source(src, "adversarial.goose")
        self.assertEqual(
            len(violations),
            count,
            f"Expected {count} violation(s) for {src!r}, got: {violations}",
        )
        self.assertEqual(violations[0].func, expected_func)

    def test_rejects_variable_in_ds_on_click(self) -> None:
        self._assert_rejected(
            "fn bad(h: quill::Html&, user_expr: const u8[:]) { h.ds_on_click(user_expr); }",
            "ds_on_click",
        )

    def test_rejects_variable_in_free_ds_on_click(self) -> None:
        self._assert_rejected(
            "fn bad(h: quill::Html&, user_expr: const u8[:]) { quill::ds_on_click(h, user_expr); }",
            "ds_on_click",
        )

    def test_rejects_str_interpolation_in_ds_show(self) -> None:
        self._assert_rejected(
            'fn bad(h: quill::Html&, id: i64) { h.ds_show(str("$selected == ", id)); }',
            "ds_show",
        )

    def test_rejects_concatenation_in_ds_text(self) -> None:
        self._assert_rejected(
            'fn bad(h: quill::Html&, suffix: const u8[:]) { h.ds_text("$prefix" + suffix); }',
            "ds_text",
        )

    def test_rejects_function_call_in_ds_on_expr(self) -> None:
        self._assert_rejected(
            'fn bad(h: quill::Html&) { h.ds_on("click", make_expr()); }',
            "ds_on",
        )

    def test_rejects_dynamic_event_name_in_ds_on(self) -> None:
        self._assert_rejected(
            'fn bad(h: quill::Html&, ev: const u8[:]) { h.ds_on(ev, "$x = 1"); }',
            "ds_on",
        )

    def test_rejects_both_dynamic_args_in_ds_on(self) -> None:
        self._assert_rejected(
            "fn bad(h: quill::Html&, ev: const u8[:], ex: const u8[:]) { quill::ds_on(h, ev, ex); }",
            "ds_on",
            count=2,
        )

    def test_rejects_struct_field_access(self) -> None:
        self._assert_rejected(
            "fn bad(h: quill::Html&, row: Row) { h.ds_text(row.expr); }",
            "ds_text",
        )

    def test_rejects_array_indexing(self) -> None:
        self._assert_rejected(
            "fn bad(h: quill::Html&, exprs: const u8[:][:]) { h.ds_on_click(exprs[0]); }",
            "ds_on_click",
        )

    def test_rejects_if_expression_returning_literals(self) -> None:
        self._assert_rejected(
            'fn bad(h: quill::Html&, cond: bool) { h.ds_show(if cond { "$a" } else { "$b" }); }',
            "ds_show",
        )

    def test_rejects_function_value_aliasing_bypass(self) -> None:
        self._assert_rejected(
            'fn bad(h: quill::Html&, x: const u8[:]) { apply(h, quill::ds_on_click, x); }',
            "ds_on_click",
        )

    def test_rejects_parenthesized_variable(self) -> None:
        self._assert_rejected(
            "fn bad(h: quill::Html&, x: const u8[:]) { h.ds_show((x)); }",
            "ds_show",
        )

    def test_rejects_ds_dot_alias_dynamic_arg(self) -> None:
        self._assert_rejected(
            "fn bad(h: quill::Html&, x: const u8[:]) { ds.on_click(h, x); }",
            "ds.on_click",
        )

    def test_cli_exit_codes_and_json_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            good = Path(tmp) / "good.goose"
            bad = Path(tmp) / "bad.goose"
            good.write_text('fn ok(h: Html&) { h.ds_on_click("$a = 1"); }\n', encoding="utf-8")
            bad.write_text('fn bad(h: Html&, x: const u8[:]) { h.ds_on_click(x); }\n', encoding="utf-8")

            r_good = subprocess.run(
                [sys.executable, str(LINTER_SCRIPT), str(good)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(r_good.returncode, 0, r_good.stderr)

            r_bad = subprocess.run(
                [sys.executable, str(LINTER_SCRIPT), "--json", str(bad)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(r_bad.returncode, 1)
            self.assertIn("ds_on_click", r_bad.stdout)
            self.assertIn("Security S8", r_bad.stdout)

    def test_committed_positive_and_negative_fixtures(self) -> None:
        valid_fixture = QUILL_ROOT / "tests" / "fixtures" / "s8_valid.goose"
        invalid_fixture = QUILL_ROOT / "tests" / "fixtures" / "s8_invalid_dynamic.goose"

        valid_violations = linter.lint_source(
            valid_fixture.read_text(encoding="utf-8"), str(valid_fixture)
        )
        self.assertEqual(valid_violations, [], f"s8_valid.goose failed lint: {valid_violations}")

        invalid_violations = linter.lint_source(
            invalid_fixture.read_text(encoding="utf-8"), str(invalid_fixture)
        )
        self.assertEqual(
            len(invalid_violations),
            7,
            f"Expected 7 violations in s8_invalid_dynamic.goose, got {len(invalid_violations)}: {invalid_violations}",
        )
        funcs = [v.func for v in invalid_violations]
        self.assertEqual(
            funcs,
            ["ds_on_click", "ds_on", "ds_on", "ds_show", "ds_text", "ds_on_click", "ds_show"],
        )


if __name__ == "__main__":
    unittest.main()

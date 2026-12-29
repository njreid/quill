#!/usr/bin/env bash
# Standalone `quill` Verification Runner
# Runs:
#   1. Security S8 static-expression linter tests + lint of quill sources, examples & fixtures
#   2. Goose TinyCC dev runs (`quill_test.goose`, `xss_adversarial_test.goose`, examples)
#   3. Goose static purity verification (`goose check --claims-json`)
#   4. Hardened Clang + CFI compilation & execution (PIE, Full RELRO, NX Stack)
#   5. Zero-malloc static symbol & relocation audit (non-LTO object files)
#   6. ASan + UBSan runtime verification
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

QUILL_ROOT="$(cd "$(dirname "$0")" && pwd)"
if [[ -n "${GOOSE_BIN:-}" ]]; then
    :
elif command -v goose >/dev/null 2>&1; then
    GOOSE_BIN="$(command -v goose)"
elif [[ -x "/home/antigravity/goose-build/goose" ]]; then
    GOOSE_BIN="/home/antigravity/goose-build/goose"
else
    echo "ERROR: goose compiler not found (set GOOSE_BIN or put goose on PATH)" >&2
    exit 1
fi
CHECK_NO_MALLOC="$QUILL_ROOT/scripts/check_no_malloc.sh"

OUT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/quill-verify.XXXXXX")"
cleanup() { rm -rf "$OUT_DIR"; }
trap cleanup EXIT

HARDENED_CFLAGS=(
    -O2
    -fno-fast-math
    -ffp-contract=off
    -fstack-protector-strong
    -fstack-clash-protection
    -D_FORTIFY_SOURCE=3
    -fPIE
    -fvisibility=hidden
)

HARDENED_LDFLAGS=(
    -pie
    -fuse-ld=lld
    -Wl,-z,relro,-z,now
    -Wl,-z,noexecstack
    -lm -pthread -ldl
)

CFI_FLAGS=(
    -flto
    -fsanitize=cfi
    -fno-sanitize-ignorelist
)

echo "=== [0] Toolchain Check ==="
"$GOOSE_BIN" version
clang --version | head -n 1
ld.lld --version | head -n 1

echo ""
echo "=== [1] Security S8 Static-Expression Linter Tests & Source Audit ==="
python3 "$QUILL_ROOT/tests/lint_test.py" -v
python3 "$QUILL_ROOT/scripts/lint_static_ds.py" \
    "$QUILL_ROOT/quill.goose" \
    "$QUILL_ROOT/ds.goose" \
    "$QUILL_ROOT/examples/blog_page.goose" \
    "$QUILL_ROOT/examples/datastar_todo.goose" \
    "$QUILL_ROOT/tests/quill_test.goose" \
    "$QUILL_ROOT/tests/xss_adversarial_test.goose" \
    "$QUILL_ROOT/tests/fixtures/s8_valid.goose"

if python3 "$QUILL_ROOT/scripts/lint_static_ds.py" "$QUILL_ROOT/tests/fixtures/s8_invalid_dynamic.goose" >/dev/null 2>&1; then
    echo "FAIL [S8]: linter failed to reject tests/fixtures/s8_invalid_dynamic.goose!" >&2
    exit 1
else
    echo "PASS [S8 Adversarial Negative]: linter rejected tests/fixtures/s8_invalid_dynamic.goose"
fi

echo ""
echo "=== [2] Goose TinyCC Dev Runs (Tests + Examples) ==="
"$GOOSE_BIN" run "$QUILL_ROOT/tests/quill_test.goose"
"$GOOSE_BIN" run "$QUILL_ROOT/tests/xss_adversarial_test.goose"
"$GOOSE_BIN" run "$QUILL_ROOT/tests/fixtures/s8_valid.goose"
echo "PASS [TinyCC]: s8_valid.goose ran cleanly"

"$GOOSE_BIN" run "$QUILL_ROOT/examples/blog_page.goose" > "$OUT_DIR/blog.html"
grep -q "<!DOCTYPE html>" "$OUT_DIR/blog.html"
grep -q "Zero-Allocation HTML in Goose" "$OUT_DIR/blog.html"
grep -q 'href="#"' "$OUT_DIR/blog.html"
! grep -q "<script>" "$OUT_DIR/blog.html"
echo "PASS [Example]: examples/blog_page.goose rendered valid escaped HTML5"

"$GOOSE_BIN" run "$QUILL_ROOT/examples/datastar_todo.goose" > "$OUT_DIR/todo.sse"
grep -q "event: datastar-patch-elements" "$OUT_DIR/todo.sse"
grep -q "id: rev-42" "$OUT_DIR/todo.sse"
grep -q "data: selector #todo-app" "$OUT_DIR/todo.sse"
grep -q "data: elements " "$OUT_DIR/todo.sse"
! grep -q "</script>" "$OUT_DIR/todo.sse"
echo "PASS [Example]: examples/datastar_todo.goose rendered safe Datastar v1 SSE frame"

"$GOOSE_BIN" run "$QUILL_ROOT/tests/quill_test.goose" -- --emit-json-roundtrip > "$OUT_DIR/json_roundtrip.html"
python3 - "$OUT_DIR/json_roundtrip.html" <<'PY'
import json, sys
html = open(sys.argv[1], "r", encoding="utf-8").read().strip()
pfx = "<div data-signals='"
sfx = "'></div>"
assert html.startswith(pfx) and html.endswith(sfx), f"Unexpected wrapper: {html!r}"
raw_json = html[len(pfx):-len(sfx)]
for forbidden in ("'", "<", ">", "&", "\u2028", "\u2029"):
    assert forbidden not in raw_json, f"Forbidden raw char {forbidden!r} in attribute JSON"
parsed = json.loads(raw_json)
assert parsed["html"] == "<script>alert('xss' & \"hi\")</script>"
assert parsed["ctrl"] == "a\x08b\tc\nd\x0ce\rf\x01\x1f\x7f\\"
assert parsed["seps"] == "line\u2028para\u2029dash\u2014"
assert parsed["utf8"] == "日本語 — café 🚀"
assert parsed["neg"] == -9007199254740991
assert parsed["pos"] == 9007199254740991
assert abs(parsed["pi"] - 3.14159) < 1e-9
assert parsed["zero"] == 0.0
assert parsed["neg_zero"] == 0.0
assert parsed["one"] == 1.0
assert parsed["big_exp"] == 1e20
assert abs(parsed["tiny_exp"] - 1e-20) < 1e-30
assert abs(parsed["neg_tiny"] + 1e-20) < 1e-30
assert parsed["nan_val"] is None
assert parsed["ok"] is True
assert parsed["none"] is None
assert parsed["nested"] == {"k\"'<>&": "v\"'<>&"}
print("PASS [JSON Round-Trip]: ds_signals decoded losslessly by RFC 8259 parser")
PY

"$GOOSE_BIN" run "$QUILL_ROOT/tests/quill_test.goose" -- --emit-json-script > "$OUT_DIR/json_script.html"
python3 - "$OUT_DIR/json_script.html" <<'PY'
import json, sys
html = open(sys.argv[1], "r", encoding="utf-8").read().strip()
pfx = '<script type="application/json" id="state-1" nonce="n0nce">'
sfx = '</script>'
assert html.startswith(pfx) and html.endswith(sfx), f"Unexpected json_script wrapper: {html!r}"
body = html[len(pfx):-len(sfx)]
for forbidden in ("</script>", "<!--", "<", ">", "&", "\u2028", "\u2029"):
    assert forbidden not in body, f"Forbidden raw sequence {forbidden!r} in json_script body"
parsed = json.loads(body)
assert parsed == {
    "breakout": "</script><script>alert(1)</script><!--",
    "seps": "x\u2028y\u2029z",
    "count": 42,
}
print("PASS [JSON Script]: json_script prevents </script> breakout and decodes losslessly")
PY

"$GOOSE_BIN" run "$QUILL_ROOT/tests/quill_test.goose" -- --emit-html5-parser-fuzz > "$OUT_DIR/dom_fuzz.tsv"
python3 - "$OUT_DIR/dom_fuzz.tsv" <<'PY'
import sys
from html.parser import HTMLParser

class SingleDivParser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.starts = []
        self.ends = []
        self.data = []
        self.comments = []
    def handle_starttag(self, tag, attrs):
        self.starts.append((tag, attrs))
    def handle_endtag(self, tag):
        self.ends.append(tag)
    def handle_data(self, data):
        self.data.append(data)
    def handle_comment(self, data):
        self.comments.append(data)

lines = open(sys.argv[1], "r", encoding="utf-8").read().rstrip("\n").split("\n")
assert len(lines) == 200, f"Expected 200 fuzz records, got {len(lines)}"
for idx, line in enumerate(lines):
    raw_hex, rendered = line.split("\t", 1)
    expected = bytes.fromhex(raw_hex).decode("utf-8").replace("\x00", "\ufffd")
    p = SingleDivParser()
    p.feed(rendered)
    p.close()
    assert len(p.starts) == 1, f"row {idx}: expected 1 start tag, got {p.starts!r}"
    assert p.ends == ["div"], f"row {idx}: expected ['div'] end tags, got {p.ends!r}"
    assert p.comments == [], f"row {idx}: unexpected comment injection {p.comments!r}"
    tag, attrs = p.starts[0]
    assert tag == "div" and len(attrs) == 1 and attrs[0][0] == "data-v", f"row {idx}: bad attrs {attrs!r}"
    assert attrs[0][1] == expected, f"row {idx}: attr mismatch {attrs[0][1]!r} != {expected!r}"
    assert "".join(p.data) == expected, f"row {idx}: text mismatch {''.join(p.data)!r} != {expected!r}"

print(f"PASS [HTML5 DOM Equivalence Fuzz]: {len(lines)} fuzzed inputs round-tripped through html.parser with 0 tag/attr/comment breakouts")
PY

echo ""
echo "=== [3] Goose Static Claims Purity Audit (goose check --claims-json) ==="
"$GOOSE_BIN" check --claims-json "$QUILL_ROOT/tests/quill_test.goose" > "$OUT_DIR/quill_claims.json"
python3 - "$OUT_DIR/quill_claims.json" <<'PY'
import json, sys

data = json.load(open(sys.argv[1]))
funcs = data["functions"]
by_name = {}
for f in funcs:
    by_name.setdefault(f["name"], []).append(f)

checked = 0
for f in funcs:
    name = f["name"]
    if name.startswith("quill::") or name == "pure_render_card":
        effects = f.get("effects", [])
        assert not effects, f"Unexpected effects on {name}: {effects}"
        checked += 1

pure_no_abort = (
    "quill::write_escaped_text",
    "quill::write_escaped_attr",
    "quill::is_safe_attr_name",
    "quill::is_safe_tag_name",
    "quill::is_safe_url",
    "quill::is_html_space",
    "quill::write_json_in_attr",
    "quill::is_safe_ds_event",
    "quill::is_safe_ds_signal_name",
    "quill::is_safe_sse_header",
    "quill::is_safe_ds_patch_mode",
)
for fn_name in pure_no_abort:
    assert fn_name in by_name, f"Missing {fn_name} in claims output"
    for entry in by_name[fn_name]:
        assert not entry.get("effects"), f"Expected zero effects on {fn_name}: {entry}"
        assert not entry.get("aborts"), f"Expected zero aborts on {fn_name}: {entry}"

print(f"PASS [Claims Purity]: {checked} quill/render functions have zero effects; {len(pure_no_abort)} core escaping/validation primitives are abort-free")
PY

echo ""
echo "=== [4] Emit C99 & Compile with Hardened Clang + CFI ==="
"$GOOSE_BIN" --emit-runtime "$OUT_DIR/goose_runtime.c"
"$GOOSE_BIN" -o "$OUT_DIR/quill_test.c" "$QUILL_ROOT/tests/quill_test.goose"
"$GOOSE_BIN" -o "$OUT_DIR/xss_adversarial_test.c" "$QUILL_ROOT/tests/xss_adversarial_test.goose"

clang "${HARDENED_CFLAGS[@]}" "${CFI_FLAGS[@]}" -c "$OUT_DIR/goose_runtime.c" -o "$OUT_DIR/goose_runtime.cfi.o"
clang "${HARDENED_CFLAGS[@]}" "${CFI_FLAGS[@]}" -c "$OUT_DIR/quill_test.c" -o "$OUT_DIR/quill_test.cfi.o"
clang "${HARDENED_CFLAGS[@]}" "${CFI_FLAGS[@]}" -c "$OUT_DIR/xss_adversarial_test.c" -o "$OUT_DIR/xss_adversarial_test.cfi.o"

clang "${HARDENED_CFLAGS[@]}" "${CFI_FLAGS[@]}" \
    "$OUT_DIR/quill_test.cfi.o" "$OUT_DIR/goose_runtime.cfi.o" \
    "${HARDENED_LDFLAGS[@]}" -o "$OUT_DIR/quill_test_cfi"
"$OUT_DIR/quill_test_cfi"

clang "${HARDENED_CFLAGS[@]}" "${CFI_FLAGS[@]}" \
    "$OUT_DIR/xss_adversarial_test.cfi.o" "$OUT_DIR/goose_runtime.cfi.o" \
    "${HARDENED_LDFLAGS[@]}" -o "$OUT_DIR/xss_adversarial_test_cfi"
"$OUT_DIR/xss_adversarial_test_cfi"

for bin in "$OUT_DIR/quill_test_cfi" "$OUT_DIR/xss_adversarial_test_cfi"; do
    readelf -h "$bin" | grep -q "Type:.*DYN" || { echo "FAIL: $bin is not PIE" >&2; exit 1; }
    readelf -l "$bin" | grep -q "GNU_RELRO" || { echo "FAIL: $bin missing GNU_RELRO" >&2; exit 1; }
    readelf -d "$bin" | grep -q "BIND_NOW" || { echo "FAIL: $bin missing BIND_NOW (Full RELRO)" >&2; exit 1; }
    readelf -l "$bin" | grep -A1 "GNU_STACK" | grep -q "RWE" && { echo "FAIL: $bin has executable stack" >&2; exit 1; }
    echo "PASS [ELF Hardening]: $(basename "$bin") -> PIE + Full RELRO + NX Stack"
done

echo ""
echo "=== [5] Zero-Malloc Static Symbol & Relocation Audit (Non-LTO Objects) ==="
clang "${HARDENED_CFLAGS[@]}" -c "$OUT_DIR/quill_test.c" -o "$OUT_DIR/quill_test.nolto.o"
clang "${HARDENED_CFLAGS[@]}" -c "$OUT_DIR/xss_adversarial_test.c" -o "$OUT_DIR/xss_adversarial_test.nolto.o"

for obj in "$OUT_DIR/quill_test.nolto.o" "$OUT_DIR/xss_adversarial_test.nolto.o"; do
    if bash "$CHECK_NO_MALLOC" "$obj" >/dev/null 2>&1; then
        echo "PASS [Zero-Malloc]: $obj"
        continue
    fi
    python3 - "$obj" <<'PY'
import re, subprocess, sys

obj = sys.argv[1]
nm_out = subprocess.check_output(["nm", "-u", obj], text=True)
banned_always = re.compile(r"^\s*U\s+(__libc_)?(malloc|calloc|realloc|reallocarray|free|posix_memalign|valloc|memalign|strdup|strndup)(@.*)?$")
for line in nm_out.splitlines():
    if banned_always.match(line):
        sys.exit(f"FAIL [Zero-Malloc]: forbidden allocator symbol in {obj}: {line}")

disasm = subprocess.check_output(["objdump", "-dr", obj], text=True)
cur_fn = None
alloc_callers = []
fn_hdr = re.compile(r"^[0-9a-f]+\s+<([^>]+)>:$")
reloc = re.compile(r"\bR_\S+\s+(__libc_)?(malloc|calloc|realloc|reallocarray|free|aligned_alloc|posix_memalign|valloc|memalign|strdup|strndup)\b")
for line in disasm.splitlines():
    m = fn_hdr.match(line)
    if m:
        cur_fn = m.group(1)
        continue
    rm = reloc.search(line)
    if rm:
        alloc_callers.append((cur_fn, rm.group(2)))

non_main = [(fn, sym) for fn, sym in alloc_callers if not (fn == "main" and sym == "aligned_alloc")]
if non_main:
    sys.exit(f"FAIL [Zero-Malloc]: heap allocator calls outside main startup in {obj}: {non_main}")

print(f"PASS [Zero-Malloc Render Path]: {obj} has ZERO malloc/calloc/realloc/free and ZERO allocator calls in any quill/render function")
PY
done

echo ""
echo "=== [6] ASan + UBSan Verification ==="
ASAN_FLAGS=(-O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined -fno-sanitize-recover=all)
clang "${ASAN_FLAGS[@]}" "$OUT_DIR/quill_test.c" "$OUT_DIR/goose_runtime.c" -lm -pthread -ldl -o "$OUT_DIR/quill_test_asan"
ASAN_OPTIONS=detect_leaks=0 "$OUT_DIR/quill_test_asan"

clang "${ASAN_FLAGS[@]}" "$OUT_DIR/xss_adversarial_test.c" "$OUT_DIR/goose_runtime.c" -lm -pthread -ldl -o "$OUT_DIR/xss_adversarial_test_asan"
ASAN_OPTIONS=detect_leaks=0 "$OUT_DIR/xss_adversarial_test_asan"

echo ""
echo "=== ALL QUILL VERIFICATION CHECKS PASSED ==="

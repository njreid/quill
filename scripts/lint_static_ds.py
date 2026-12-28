#!/usr/bin/env python3
"""Gander Security S8 Static-Expression Linter for `quill` Datastar helpers.

Enforces Section 11.3 #6:
  `ds_on_click`, `ds_on`, `ds_show`, and `ds_text` (in both UFCS method form
  and free-function / namespaced form) MUST ONLY accept compile-time string
  literals for their reactive expression (and event) arguments.

Rejects:
  - Variables / identifiers / constants / struct fields
  - Function calls (e.g. `str(...)`, `build_expr()`)
  - Concatenation / binary / conditional / match expressions
  - Array/slice indexing or slicing
  - Missing/excess arguments on protected calls
  - Passing protected Datastar helpers as higher-order function values / aliases

Handles Goose lexical grammar accurately:
  - Line comments (`// ...`)
  - Nested block comments (`/* ... /* ... */ ... */`)
  - Quoted string literals (`"..."`) with backslash escapes
  - Single-line and multi-line raw string literals (`\"\"\"...\"\"\"`)
  - Character literals (`'a'`, `'\\''`, `'\\x20'`)
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from dataclasses import dataclass, asdict
from pathlib import Path
from typing import List, Optional, Sequence, Tuple


# Protected Datastar functions -> (ufcs_literal_arg_indices, free_fn_literal_arg_indices, expected_ufcs_arity, expected_free_arity)
# UFCS:  `h.ds_on_click(expr)`        -> arg 0 must be literal (1 arg)
# Free:  `ds_on_click(h, expr)`       -> arg 1 must be literal (2 args)
# UFCS:  `h.ds_on(event, expr)`       -> args 0, 1 must be literals (2 args)
# Free:  `ds_on(h, event, expr)`      -> args 1, 2 must be literals (3 args)
# Also supports `ds.on_click`, `ds.on`, `ds.show`, `ds.text` if used as module-style prefix!
PROTECTED_FUNCS = {
    "ds_on_click": ((0,), (1,), 1, 2),
    "ds_on": ((0, 1), (1, 2), 2, 3),
    "ds_show": ((0,), (1,), 1, 2),
    "ds_text": ((0,), (1,), 1, 2),
}

# Legacy / alternative `ds.on_click(...)` spellings if a caller aliases or wraps `ds`
DOT_PROTECTED_NAMES = {
    "on_click": ("ds_on_click", (0,), (1,), 1, 2),
    "on": ("ds_on", (0, 1), (1, 2), 2, 3),
    "show": ("ds_show", (0,), (1,), 1, 2),
    "text": ("ds_text", (0,), (1,), 1, 2),
}


@dataclass(frozen=True)
class Token:
    kind: str  # IDENT, STRING, CHAR, PUNCT, OTHER
    value: str
    line: int
    col: int


@dataclass(frozen=True)
class Violation:
    file: str
    line: int
    col: int
    func: str
    message: str
    snippet: str

    def format_text(self) -> str:
        return f"{self.file}:{self.line}:{self.col}: [S8] {self.func}: {self.message} (got: {self.snippet})"


def tokenize_goose(source: str) -> List[Token]:
    """Tokenize Goose source while faithfully skipping comments and recognizing literals."""
    tokens: List[Token] = []
    n = len(source)
    i = 0
    line = 1
    col = 1

    def advance(count: int = 1) -> None:
        nonlocal i, line, col
        for _ in range(count):
            if i < n:
                if source[i] == "\n":
                    line += 1
                    col = 1
                else:
                    col += 1
                i += 1

    while i < n:
        ch = source[i]

        # Whitespace
        if ch in " \t\r\n":
            advance()
            continue

        # Line comment //
        if ch == "/" and i + 1 < n and source[i + 1] == "/":
            while i < n and source[i] != "\n":
                advance()
            continue

        # Nested block comment /* ... */
        if ch == "/" and i + 1 < n and source[i + 1] == "*":
            depth = 1
            advance(2)
            while i < n and depth > 0:
                if source[i] == "/" and i + 1 < n and source[i + 1] == "*":
                    depth += 1
                    advance(2)
                elif source[i] == "*" and i + 1 < n and source[i + 1] == "/":
                    depth -= 1
                    advance(2)
                else:
                    advance()
            continue

        # Raw string literal """..."""
        if ch == '"' and i + 2 < n and source[i : i + 3] == '"""':
            start_i, start_line, start_col = i, line, col
            advance(3)
            while i < n:
                if source[i : i + 3] == '"""':
                    advance(3)
                    break
                advance()
            tokens.append(Token("STRING", source[start_i:i], start_line, start_col))
            continue

        # Regular string literal "..."
        if ch == '"':
            start_i, start_line, start_col = i, line, col
            advance()
            while i < n:
                if source[i] == "\\":
                    advance(2 if i + 1 < n else 1)
                elif source[i] == '"':
                    advance()
                    break
                else:
                    advance()
            tokens.append(Token("STRING", source[start_i:i], start_line, start_col))
            continue

        # Character literal '...'
        if ch == "'":
            start_i, start_line, start_col = i, line, col
            advance()
            while i < n:
                if source[i] == "\\":
                    advance(2 if i + 1 < n else 1)
                elif source[i] == "'":
                    advance()
                    break
                else:
                    advance()
            tokens.append(Token("CHAR", source[start_i:i], start_line, start_col))
            continue

        # Identifier
        if ch.isalpha() or ch == "_":
            start_i, start_line, start_col = i, line, col
            while i < n and (source[i].isalnum() or source[i] == "_"):
                advance()
            tokens.append(Token("IDENT", source[start_i:i], start_line, start_col))
            continue

        # Two-character punctuation
        if i + 1 < n and source[i : i + 2] in ("::", "..", ".=", "=>", "==", "!=", "<=", ">=", "&&", "||", "+=", "-="):
            start_line, start_col = line, col
            val = source[i : i + 2]
            advance(2)
            tokens.append(Token("PUNCT", val, start_line, start_col))
            continue

        # Single-character punctuation / operators
        start_line, start_col = line, col
        advance()
        if ch in "()[]{},.;:+-*/%&|^~!=<>?":
            tokens.append(Token("PUNCT", ch, start_line, start_col))
        else:
            tokens.append(Token("OTHER", ch, start_line, start_col))

    return tokens


def parse_call_args(tokens: Sequence[Token], open_paren_idx: int) -> Tuple[List[List[Token]], int]:
    """Parse comma-separated argument token lists starting at `(` token index.

    Returns `(args, close_paren_idx)`. Handles nested `()`, `[]`, `{}`.
    """
    n = len(tokens)
    assert open_paren_idx < n and tokens[open_paren_idx].value == "("
    i = open_paren_idx + 1
    args: List[List[Token]] = []
    cur: List[Token] = []
    depth_paren = 0
    depth_brack = 0
    depth_brace = 0

    while i < n:
        tok = tokens[i]
        if tok.kind == "PUNCT":
            if tok.value == "(":
                depth_paren += 1
            elif tok.value == ")":
                if depth_paren == 0 and depth_brack == 0 and depth_brace == 0:
                    if cur or args:
                        # Handle trailing comma: `foo("a",)` has empty final cur
                        if cur:
                            args.append(cur)
                    return args, i
                depth_paren -= 1
            elif tok.value == "[":
                depth_brack += 1
            elif tok.value == "]":
                depth_brack -= 1
            elif tok.value == "{":
                depth_brace += 1
            elif tok.value == "}":
                depth_brace -= 1
            elif tok.value == "," and depth_paren == 0 and depth_brack == 0 and depth_brace == 0:
                args.append(cur)
                cur = []
                i += 1
                continue
        cur.append(tok)
        i += 1

    # Unclosed parenthesis — return whatever was parsed
    if cur:
        args.append(cur)
    return args, n - 1


def is_fn_declaration(tokens: Sequence[Token], ident_idx: int) -> bool:
    """Return True if `tokens[ident_idx]` is the name of a `fn` declaration."""
    # Pattern 1: `fn ds_on_click(...)`
    if ident_idx >= 1 and tokens[ident_idx - 1].kind == "IDENT" and tokens[ident_idx - 1].value == "fn":
        return True
    # Pattern 2: `fn quill::ds_on_click(...)` or `fn ::ds_on_click(...)`
    if ident_idx >= 2 and tokens[ident_idx - 1].value == "::":
        k = ident_idx - 2
        if k >= 0 and tokens[k].kind == "IDENT" and tokens[k].value == "fn":
            return True
        if k >= 1 and tokens[k].kind == "IDENT" and tokens[k - 1].kind == "IDENT" and tokens[k - 1].value == "fn":
            return True
    return False


def format_snippet(arg_tokens: Sequence[Token]) -> str:
    if not arg_tokens:
        return "<empty>"
    return " ".join(t.value for t in arg_tokens)


def is_single_string_literal(arg_tokens: Sequence[Token]) -> bool:
    """Strict S8 check: argument must consist of exactly ONE compile-time string literal token."""
    return len(arg_tokens) == 1 and arg_tokens[0].kind == "STRING"


def lint_source(source: str, filename: str = "<string>") -> List[Violation]:
    tokens = tokenize_goose(source)
    violations: List[Violation] = []
    n = len(tokens)
    i = 0

    while i < n:
        tok = tokens[i]
        if tok.kind != "IDENT":
            i += 1
            continue

        # Check protected names (`ds_on_click`, `ds_on`, `ds_show`, `ds_text`)
        if tok.value in PROTECTED_FUNCS:
            fn_name = tok.value
            if is_fn_declaration(tokens, i):
                i += 1
                continue

            ufcs_indices, free_indices, ufcs_arity, free_arity = PROTECTED_FUNCS[fn_name]
            is_ufcs = i >= 1 and tokens[i - 1].kind == "PUNCT" and tokens[i - 1].value == "."

            # Check for non-call reference (passing protected function as a function value / alias)
            if i + 1 >= n or tokens[i + 1].value != "(":
                # Allow `import ...` paths (none of these are module names, but guard anyway)
                prev_is_import = i >= 1 and tokens[i - 1].kind == "IDENT" and tokens[i - 1].value == "import"
                if not prev_is_import:
                    violations.append(
                        Violation(
                            file=filename,
                            line=tok.line,
                            col=tok.col,
                            func=fn_name,
                            message="protected Datastar helper cannot be referenced or passed as a function value (bypasses S8 literal check)",
                            snippet=fn_name,
                        )
                    )
                i += 1
                continue

            args, close_idx = parse_call_args(tokens, i + 1)
            lit_indices = ufcs_indices if is_ufcs else free_indices
            expected_arity = ufcs_arity if is_ufcs else free_arity

            if len(args) != expected_arity:
                violations.append(
                    Violation(
                        file=filename,
                        line=tok.line,
                        col=tok.col,
                        func=fn_name,
                        message=f"expected {expected_arity} argument(s), found {len(args)}",
                        snippet=", ".join(format_snippet(a) for a in args) or "<none>",
                    )
                )
            else:
                for arg_idx in lit_indices:
                    arg_toks = args[arg_idx]
                    if not is_single_string_literal(arg_toks):
                        err_line = arg_toks[0].line if arg_toks else tok.line
                        err_col = arg_toks[0].col if arg_toks else tok.col
                        violations.append(
                            Violation(
                                file=filename,
                                line=err_line,
                                col=err_col,
                                func=fn_name,
                                message=f"argument {arg_idx + 1} must be a compile-time string literal (Security S8)",
                                snippet=format_snippet(arg_toks),
                            )
                        )
            i += 1
            continue

        # Also catch `ds.on_click(...)`, `ds.on(...)`, `ds.show(...)`, `ds.text(...)` style calls
        if (
            tok.value == "ds"
            and i + 2 < n
            and tokens[i + 1].kind == "PUNCT"
            and tokens[i + 1].value in (".", "::")
            and tokens[i + 2].kind == "IDENT"
            and tokens[i + 2].value in DOT_PROTECTED_NAMES
        ):
            member_tok = tokens[i + 2]
            canonical, ufcs_indices, free_indices, ufcs_arity, free_arity = DOT_PROTECTED_NAMES[member_tok.value]
            if is_fn_declaration(tokens, i + 2):
                i += 3
                continue
            if i + 3 < n and tokens[i + 3].value == "(":
                args, _ = parse_call_args(tokens, i + 3)
                # `ds.on_click(h, expr)` has free arity; `ds.on_click(expr)` has ufcs arity
                if len(args) == free_arity:
                    lit_indices = free_indices
                elif len(args) == ufcs_arity:
                    lit_indices = ufcs_indices
                else:
                    violations.append(
                        Violation(
                            file=filename,
                            line=member_tok.line,
                            col=member_tok.col,
                            func=f"ds{tokens[i + 1].value}{member_tok.value}",
                            message=f"unexpected argument count ({len(args)}) for {canonical}",
                            snippet=", ".join(format_snippet(a) for a in args) or "<none>",
                        )
                    )
                    i += 3
                    continue
                for arg_idx in lit_indices:
                    arg_toks = args[arg_idx]
                    if not is_single_string_literal(arg_toks):
                        err_line = arg_toks[0].line if arg_toks else member_tok.line
                        err_col = arg_toks[0].col if arg_toks else member_tok.col
                        violations.append(
                            Violation(
                                file=filename,
                                line=err_line,
                                col=err_col,
                                func=f"ds{tokens[i + 1].value}{member_tok.value}",
                                message=f"argument {arg_idx + 1} must be a compile-time string literal (Security S8)",
                                snippet=format_snippet(arg_toks),
                            )
                        )
            i += 3
            continue

        i += 1

    return violations


def collect_goose_files(paths: Sequence[str]) -> List[Path]:
    result: List[Path] = []
    for raw in paths:
        p = Path(raw)
        if p.is_file():
            result.append(p)
        elif p.is_dir():
            for child in sorted(p.rglob("*.goose")):
                if child.is_file():
                    result.append(child)
        else:
            raise FileNotFoundError(f"Path not found: {raw}")
    return result


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Gander Security S8 static-expression linter for quill Datastar helpers."
    )
    parser.add_argument(
        "paths",
        nargs="+",
        help="One or more .goose files or directories to lint recursively.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Emit machine-readable JSON diagnostics.",
    )
    args = parser.parse_args(argv)

    try:
        files = collect_goose_files(args.paths)
    except FileNotFoundError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    all_violations: List[Violation] = []
    for path in files:
        source = path.read_text(encoding="utf-8")
        all_violations.extend(lint_source(source, str(path)))

    if args.json:
        print(json.dumps([asdict(v) for v in all_violations], indent=2))
    else:
        for v in all_violations:
            print(v.format_text(), file=sys.stderr)
        if not all_violations:
            print(f"PASS [S8 Static Datastar Lint]: {len(files)} file(s) clean")

    return 1 if all_violations else 0


if __name__ == "__main__":
    sys.exit(main())

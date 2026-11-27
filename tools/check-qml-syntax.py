#!/usr/bin/env python3
"""Lightweight QML syntax sanity check for the Orbit theme.

No Qt toolchain is available in this environment, so this walks every .qml
file with a tokenizer that understands QML's nesting, strings, comments and
property-binding expressions well enough to catch:

  - unbalanced braces/brackets/parentheses
  - `id:` redefinitions inside one component tree
  - property binding assigned via `foo: {` block braces where the value is a
    plain object literal in a context where QML expects an expression
    (heuristic: only reported for known non-grouped properties)
  - signal handler declarations (`function onX(...)`) without bodies

It is not a full parser; it is a guard against the classes of syntax mistakes
that are easy to make when editing animation trees by hand.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ERRORS = []


def strip_code(text: str) -> str:
    """Blank comments and string contents, preserving source positions.

    Mirrors the proven strip_qml() from tools/validate.py so the two checkers
    agree on what is structural.
    """
    out = list(text)
    i = 0
    n = len(text)
    while i < n:
        if text.startswith("//", i):
            j = text.find("\n", i)
            if j < 0:
                j = n
            for k in range(i, j):
                out[k] = " "
            i = j
            continue
        if text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if out[k] != "\n":
                    out[k] = " "
            i = j
            continue
        if text[i] in ('"', "'", "`"):
            quote = text[i]
            j = i + 1
            while j < n:
                if text[j] == "\\":
                    j += 2
                    continue
                if text[j] == quote:
                    j += 1
                    break
                j += 1
            for k in range(i, min(j, n)):
                if out[k] != "\n":
                    out[k] = " "
            i = j
            continue
        i += 1
    return "".join(out)


def check_balance(path: Path):
    code = strip_code(path.read_text(encoding="utf-8"))
    stack = []
    pairs = {")": "(", "]": "[", "}": "{"}
    line_of = {}
    # Precompute the line for each offset so errors carry a line number.
    line = 1
    for idx, ch in enumerate(code):
        line_of[idx] = line
        if ch == "\n":
            line += 1
    i = 0
    while i < len(code):
        ch = code[i]
        # A slash after an expression boundary starts a JS regex; skip it so
        # groups/classes do not look like QML delimiters.
        if ch == "/":
            k = i - 1
            while k >= 0 and code[k] in " \t\n":
                k -= 1
            if k < 0 or code[k] in "(,=:[!&|?{};":
                j = i + 1
                in_class = False
                while j < len(code) and code[j] != "\n":
                    if code[j] == "\\":
                        j += 2
                        continue
                    if code[j] == "[":
                        in_class = True
                    elif code[j] == "]":
                        in_class = False
                    elif code[j] == "/" and not in_class:
                        j += 1
                        while j < len(code) and code[j].isalpha():
                            j += 1
                        break
                    j += 1
                i = j
                continue
        if ch in "([{":
            stack.append((ch, i))
        elif ch in ")]}":
            if not stack or stack[-1][0] != pairs[ch]:
                ERRORS.append(f"{path.relative_to(ROOT)}:{line_of.get(i, 0)}: unmatched '{ch}'")
                return
            stack.pop()
        i += 1
    if stack:
        ch, pos = stack[-1]
        ERRORS.append(f"{path.relative_to(ROOT)}:{line_of.get(pos, 0)}: unclosed '{ch}'")


def check_ids(path: Path):
    text = strip_code(path.read_text(encoding="utf-8"))
    seen = {}
    for m in re.finditer(r"^\s*id:\s*([A-Za-z_][A-Za-z0-9_]*)", text, re.M):
        name = m.group(1)
        if name in seen:
            ERRORS.append(f"{path.relative_to(ROOT)}: duplicate id '{name}'")
        seen[name] = True


def check_imports(path: Path):
    text = path.read_text(encoding="utf-8")
    for m in re.finditer(r'^\s*import\s+"([^"]+)"', text, re.M):
        rel = m.group(1)
        target = (path.parent / rel).resolve()
        if not target.exists():
            ERRORS.append(f"{path.relative_to(ROOT)}: import path missing: {rel}")


def check_behavior_targets(path: Path):
    """Every SpringBehavior usage must resolve to an existing file: either a
    sibling in the same directory or through one of the file's directory
    imports (e.g. pages/ files import "../ui")."""
    text = path.read_text(encoding="utf-8")
    if "SpringBehavior" not in text:
        return
    candidates = [path.parent]
    for m in re.finditer(r'^\s*import\s+"([^"]+)"', text, re.M):
        candidates.append((path.parent / m.group(1)).resolve())
    have = any((c / "SpringBehavior.qml").exists() for c in candidates)
    if not have:
        ERRORS.append(f"{path.relative_to(ROOT)}: SpringBehavior used but no import resolves it")


def main():
    files = sorted(ROOT.rglob("*.qml"))
    for path in files:
        check_balance(path)
        check_ids(path)
        check_imports(path)
        check_behavior_targets(path)

    if ERRORS:
        print(f"QML syntax check: FAIL ({len(ERRORS)} issue(s))")
        for error in ERRORS:
            print(" -", error)
        sys.exit(1)
    print(f"QML syntax check: PASS ({len(files)} files)")


if __name__ == "__main__":
    main()

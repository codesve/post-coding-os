#!/usr/bin/env bash
# Verify the L2 archive: Lua/Python syntax, all Lua unit tests and offline
# provider tests, eight 1080x1440 PNGs (Chinese and English sets) with valid
# CRCs and no text metadata, README image references, and generic privacy
# boundaries with external denylist injection.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

pass() { printf 'PASS: %s\n' "$*"; }
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

# 1. Lua syntax checks.
if ! command -v luac >/dev/null 2>&1; then
  fail "luac not found; cannot check Lua syntax"
fi
if ! command -v lua >/dev/null 2>&1; then
  fail "lua not found; cannot run Lua unit tests"
fi

luac -p "$root"/hammerspoon/*.lua "$root"/tests/*.lua
pass "Lua syntax checks passed for all module and test files"

# 2. Python syntax check for the quota provider and its offline tests.
python3 - "$root/hammerspoon/quota_provider.py" "$root/tests/test_quota_provider.py" <<'PY'
import sys
from pathlib import Path

for name in sys.argv[1:]:
    path = Path(name)
    compile(path.read_text(encoding="utf-8"), str(path), "exec")
    print(f"{path.name}: Python syntax ok")
PY
pass "Python syntax checks passed for the quota provider and tests"

# 3. Run every Lua unit test from the archive root.
(
  cd "$root"
  for test_file in tests/test_*.lua; do
    printf 'RUN: %s\n' "$test_file"
    lua "$test_file"
  done
)
pass "All Lua unit tests passed"

# 4. Run the offline Python provider tests.
python3 -B "$root/tests/test_quota_provider.py"
pass "Python provider tests passed"

# 5. Eight PNG assets (Chinese originals + English set) must be exactly 1080x1440,
#    carry valid chunk CRCs, and contain no PNG text metadata chunks.
python3 - "$root/assets" <<'PY'
import struct
import sys
import zlib
from pathlib import Path

assets = Path(sys.argv[1])
bases = [
    "01-cover",
    "02-shortcuts",
    "03-window-engine",
    "04-utilities",
]
expected = {f"{base}.png" for base in bases} | {f"{base}-en.png" for base in bases}
actual = {p.name for p in assets.glob("*.png")}
assert actual == expected, f"unexpected PNG set: {sorted(actual)}"
for name in sorted(expected):
    data = (assets / name).read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", f"{name}: not a PNG"
    width, height = struct.unpack(">II", data[16:24])
    assert (width, height) == (1080, 1440), f"{name}: {width}x{height} != 1080x1440"
    pos = 8
    saw_iend = False
    while pos < len(data):
        assert pos + 12 <= len(data), f"{name}: truncated chunk header"
        length = struct.unpack(">I", data[pos:pos+4])[0]
        ctype = data[pos+4:pos+8]
        chunk_end = pos + 12 + length
        assert chunk_end <= len(data), f"{name}: truncated chunk {ctype!r}"
        payload = data[pos+8:pos+8+length]
        crc_stored = struct.unpack(">I", data[pos+8+length:chunk_end])[0]
        crc_calc = zlib.crc32(ctype + payload) & 0xFFFFFFFF
        assert crc_stored == crc_calc, f"{name}: bad CRC in chunk {ctype!r}"
        assert ctype not in {b"tEXt", b"iTXt", b"zTXt"}, f"{name}: unexpected PNG text metadata {ctype!r}"
        if ctype == b"IEND":
            saw_iend = True
        pos = chunk_end
    assert saw_iend and pos == len(data), f"{name}: missing or trailing IEND data"
    print(f"{name}: {width}x{height}, {len(data)} bytes, CRC ok, no text metadata")
PY
pass "PNG assets: 8 files are 1080×1440 with valid CRCs and no text metadata"

# 6. README image references must resolve and use the right language set.
python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
link_re = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
bases = [
    "01-cover",
    "02-shortcuts",
    "03-window-engine",
    "04-utilities",
]

def png_refs(md_path):
    text = md_path.read_text(encoding="utf-8")
    refs = []
    for target in link_re.findall(text):
        target = target.strip()
        if target.startswith(("http://", "https://", "mailto:", "#")):
            continue
        target = target.split("#", 1)[0]
        if target.lower().endswith(".png"):
            refs.append(target)
    return refs

docs = [
    (root / "README.md", png_refs(root / "README.md")),
    (root / "README-zh.md", png_refs(root / "README-zh.md")),
    (root / "assets" / "README.md", png_refs(root / "assets" / "README.md")),
]

en_expected = {f"assets/{base}-en.png" for base in bases}
zh_expected = {f"assets/{base}.png" for base in bases}
assert set(docs[0][1]) == en_expected, f"README.md PNG refs mismatch: {sorted(docs[0][1])}"
assert set(docs[1][1]) == zh_expected, f"README-zh.md PNG refs mismatch: {sorted(docs[1][1])}"
assets_names = {Path(ref).name for ref in docs[2][1]}
all_names = {f"{base}-en.png" for base in bases} | {f"{base}.png" for base in bases}
assert assets_names == all_names, f"assets/README.md PNG refs mismatch: {sorted(assets_names)}"

for md_path, refs in docs:
    for ref in refs:
        resolved = (md_path.parent / ref).resolve()
        assert resolved.is_file(), f"{md_path.name}: missing referenced image {ref}"
    print(f"{md_path.relative_to(root)}: {len(refs)} PNG references resolve")
PY
pass "README image references resolve to the English and Chinese PNG sets"

# 7. Privacy boundary scan for text files in this directory.
python3 - "$root" <<'PY'
import os
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
text_suffixes = {".md", ".lua", ".py", ".sh", ".json", ".txt", ".yaml", ".yml"}
files = []
for path in root.rglob("*"):
    if path.is_file() and path.suffix in text_suffixes:
        files.append(path)

patterns = {
    "absolute user path": re.compile(r"/(?:Users|home)/[A-Za-z0-9._-]+"),
    "home-relative path": re.compile(r"~/(?:\.config|code|projects)/"),
    "private key": re.compile(r"BEGIN [A-Z ]*PRIVATE KEY"),
    "token-like secret": re.compile(
        r"\b(?:"
        r"gh[pousr]_[A-Za-z0-9_]{20,}|"
        r"github_pat_[A-Za-z0-9_]{20,}|"
        r"sk-(?:proj-|svcacct-|admin-)?[A-Za-z0-9_-]{16,}|"
        r"(?:sk|pk|rk)_(?:live|test)_[A-Za-z0-9]{16,}|"
        r"(?:AKIA|ASIA)[0-9A-Z]{16}|"
        r"AIza[0-9A-Za-z_-]{35}|"
        r"xox[baprs]-[A-Za-z0-9-]{10,}|"
        r"hf_[A-Za-z0-9]{20,}|"
        r"glpat-[A-Za-z0-9_-]{20,}|"
        r"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"
        r")"
    ),
    "credential assignment": re.compile(
        r"(?i)\b(?:api[_-]?key|access[_-]?token|secret[_-]?key|password)\s*[:=]\s*[\"'][A-Za-z0-9._-]{16,}[\"']"
    ),
    "bearer token": re.compile(r"\bBearer\s+[A-Za-z0-9._-]{20,}"),
    "email address": re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"),
    "IPv4 address": re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b"),
}

# Private denylist terms are injected externally (env or file), never stored here.
injected_terms = []
for raw in os.environ.get("L2_PRIVACY_DENYLIST", "").splitlines():
    for part in raw.split(","):
        if part.strip():
            injected_terms.append(part.strip())
denylist_file = os.environ.get("L2_PRIVACY_DENYLIST_FILE", "")
if denylist_file:
    with open(denylist_file, encoding="utf-8") as handle:
        for term in handle:
            if term.strip():
                injected_terms.append(term.strip())

violations = []
for path in sorted(files):
    rel = path.relative_to(root)
    text = path.read_text(encoding="utf-8")
    for number, line in enumerate(text.splitlines(), 1):
        for label, pattern in patterns.items():
            if pattern.search(line):
                violations.append(f"{rel}:{number}: {label}")
        for term in injected_terms:
            if term.casefold() in line.casefold():
                violations.append(f"{rel}:{number}: injected denylist term")
if violations:
    raise SystemExit("privacy scan failed:\n" + "\n".join(violations))
print(f"privacy scan passed: {len(files)} text files (including Python), no absolute user paths, home-relative config paths, emails, IPs, keys or tokens; injected terms checked: {len(injected_terms)}")
PY
pass "Privacy boundary scan (text files)"

printf 'All L2 archive checks passed\n'

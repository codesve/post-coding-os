#!/usr/bin/env bash
# Verify the L3 archive: configuration syntax, archive inventory, eight
# 1080x1440 PNGs with valid CRCs and no text metadata, README references,
# and a privacy boundary scan with optional external denylist terms.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

pass() { printf 'PASS: %s\n' "$*"; }
skip() { printf 'SKIP: %s\n' "$*"; }
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

for tool in bash python3 zsh luac; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    fail "$tool not found; cannot verify the archive"
  fi
done

# 1. Archive inventory matches the documented file layout.
python3 - "$root" <<'PY'
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
expected = {
    "rex/init.lua",
    "rex/copy_mode.lua",
    "rex/copy_view.lua",
    "rex/themes/tokyo-night.conf",
    "zsh/.zshenv",
    "zsh/.zprofile",
    "zsh/.zshrc",
    "zsh/starship.toml",
    "examples/README.md",
    "examples/remote-host.lua",
}
actual = set()
for folder in ("rex", "zsh", "examples"):
    base = root / folder
    for path in base.rglob("*"):
        if path.is_file():
            actual.add(path.relative_to(root).as_posix())
if actual != expected:
    fail(f"archive inventory mismatch: {sorted(actual ^ expected)}")
print("archive inventory: 4 Rex files, 4 Zsh files, 2 example files")
PY
pass "Archive inventory matches the documented file layout"

# 2. Privacy boundary scan for text files in this directory. Violations report
#    only the file, line and category; matched source text is never echoed.
#    This runs before configuration parsing, theme checks and README link
#    validation so a disallowed value in any text target or key is never echoed.
python3 - "$root" <<'PY'
import os
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
text_suffixes = {".md", ".lua", ".sh", ".toml", ".conf", ".txt", ".json", ".yaml", ".yml"}
text_names = {".zshenv", ".zprofile", ".zshrc", "verify.sh"}
files = []
for path in root.rglob("*"):
    if path.is_file() and (path.suffix in text_suffixes or path.name in text_names):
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
        r"(?i)\b(?:api[_-]?key|access[_-]?token|auth[_-]?token|secret[_-]?key|client[_-]?secret|password|passwd|token)"
        r"\s*[:=]\s*[\"']?[^\s\"']{8,}[\"']?"
    ),
    "bearer token": re.compile(r"\bBearer\s+[A-Za-z0-9._-]{20,}"),
    "email address": re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"),
    "IPv4 address": re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b"),
}

# Denylist terms are supplied externally through the environment or a file.
injected_terms = []
for raw in os.environ.get("L3_PRIVACY_DENYLIST", "").splitlines():
    for part in raw.split(","):
        if part.strip():
            injected_terms.append(part.strip())
denylist_file = os.environ.get("L3_PRIVACY_DENYLIST_FILE", "")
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
print(f"privacy scan passed: {len(files)} text files, no absolute user paths, home-relative paths, private keys, emails, IPs or tokens; injected terms checked: {len(injected_terms)}")
PY
pass "Privacy boundary scan (text files)"

# 3. Shell, Zsh, Lua, TOML and theme syntax checks.
if ! bash -n "$root/verify.sh" >/dev/null 2>&1; then
  fail "Bash syntax check failed for verify.sh"
fi
for shell_file in "$root/zsh/.zshenv" "$root/zsh/.zprofile" "$root/zsh/.zshrc"; do
  if ! zsh -n "$shell_file" >/dev/null 2>&1; then
    fail "Zsh syntax check failed for $(basename "$shell_file")"
  fi
done
pass "Shell and Zsh syntax checks passed"

if ! luac -p "$root"/rex/*.lua "$root"/examples/*.lua >/dev/null 2>&1; then
  fail "Lua syntax check failed for Rex or example files"
fi
pass "Lua syntax checks passed for Rex and example files"

python3 - "$root/zsh/starship.toml" "$root/rex/themes/tokyo-night.conf" <<'PY'
import sys
import tomllib
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

starship_path = Path(sys.argv[1])
try:
    with starship_path.open("rb") as handle:
        data = tomllib.load(handle)
except Exception as exc:
    fail(f"{starship_path.name}: TOML parse failed ({type(exc).__name__})")

tables = {key: value for key, value in data.items() if isinstance(value, dict)}
scalars = {key: value for key, value in data.items() if not isinstance(value, dict)}
expected_tables = {
    "character",
    "directory",
    "git_branch",
    "git_status",
    "nodejs",
    "rust",
    "golang",
    "php",
    "java",
    "cmd_duration",
}
if set(tables) != expected_tables:
    fail(f"{starship_path.name}: expected 10 tables, found {len(tables)}")
if set(scalars) != {"format", "add_newline"}:
    fail(f"{starship_path.name}: expected 2 scalar keys, found {len(scalars)}")
if not isinstance(scalars["format"], str) or not scalars["format"].strip():
    fail(f"{starship_path.name}: scalar format must be a non-empty string")
if scalars["add_newline"] is not True:
    fail(f"{starship_path.name}: scalar add_newline must be true")
print(f"toml: {starship_path.name} parsed (10 tables + 2 scalars)")

theme_path = Path(sys.argv[2])
allowed_keys = {
    "background",
    "foreground",
    "cursor-color",
    "cursor-text",
    "selection-background",
    "selection-foreground",
    "palette",
}
for number, raw in enumerate(theme_path.read_text(encoding="utf-8").splitlines(), 1):
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    if "=" not in line:
        fail(f"{theme_path.name}:{number}: expected key = value")
    key, value = (part.strip() for part in line.split("=", 1))
    if key not in allowed_keys:
        fail(f"{theme_path.name}:{number}: unexpected key")
    if not value:
        fail(f"{theme_path.name}:{number}: empty value")
print(f"theme: {theme_path.name} parsed as key = value lines")
PY
pass "TOML and Rex theme syntax checks passed"

if command -v rex >/dev/null 2>&1; then
  init_out="$(rex config check "$root/rex/init.lua" 2>&1)" || fail "rex config check failed for rex/init.lua"
  bindings="$(printf '%s\n' "$init_out" | awk '/^bindings:/ {print $2; exit}')"
  actions="$(printf '%s\n' "$init_out" | awk '/^actions:/ {print $2; exit}')"
  if [ "$bindings" != "59" ] || [ "$actions" != "10" ]; then
    fail "Rex config check reported bindings=${bindings:-?} actions=${actions:-?}; expected 59 and 10"
  fi
  rex config check "$root/examples/remote-host.lua" >/dev/null 2>&1 || fail "rex config check failed for examples/remote-host.lua"
  pass "Rex config check passed: rex/init.lua loads 59 bindings and 10 custom actions; example host loads"
else
  skip "rex CLI not found; skipped rex config check"
fi

# 4. Configuration and example comments are English only (no CJK characters).
python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
cjk = re.compile(r"[\u3400-\u9fff]")
checked = []
for folder in ("rex", "zsh", "examples"):
    for path in sorted((root / folder).rglob("*")):
        if path.is_file():
            text = path.read_text(encoding="utf-8")
            if cjk.search(text):
                fail(f"{path.relative_to(root)}: non-English text in configuration/example files")
            checked.append(path.relative_to(root).as_posix())
print(f"English-only check: {len(checked)} configuration and example files")
PY
pass "Configuration and example files use English-only text"

# 5. Eight PNG assets (Chinese originals + English set) must be exactly 1080x1440,
#    carry valid chunk CRCs, and contain no PNG text metadata chunks.
python3 - "$root/assets" <<'PY'
import struct
import sys
import zlib
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

assets = Path(sys.argv[1])
bases = [
    "01-cover",
    "02-keymap-migration",
    "03-multi-host",
    "04-mobile-zsh",
]
expected = {f"{base}.png" for base in bases} | {f"{base}-en.png" for base in bases}
actual = {p.name for p in assets.glob("*.png")}
if actual != expected:
    fail(f"unexpected PNG set: {sorted(actual ^ expected)}")
for name in sorted(expected):
    data = (assets / name).read_bytes()
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        fail(f"{name}: not a PNG")
    width, height = struct.unpack(">II", data[16:24])
    if (width, height) != (1080, 1440):
        fail(f"{name}: {width}x{height} != 1080x1440")
    pos = 8
    saw_iend = False
    while pos < len(data):
        if pos + 12 > len(data):
            fail(f"{name}: truncated chunk header")
        length = struct.unpack(">I", data[pos:pos+4])[0]
        ctype = data[pos+4:pos+8]
        chunk_end = pos + 12 + length
        if chunk_end > len(data):
            fail(f"{name}: truncated chunk {ctype!r}")
        payload = data[pos+8:pos+8+length]
        crc_stored = struct.unpack(">I", data[pos+8+length:chunk_end])[0]
        crc_calc = zlib.crc32(ctype + payload) & 0xFFFFFFFF
        if crc_stored != crc_calc:
            fail(f"{name}: bad CRC in chunk {ctype!r}")
        if ctype in {b"tEXt", b"iTXt", b"zTXt"}:
            fail(f"{name}: unexpected PNG text metadata {ctype!r}")
        if ctype == b"IEND":
            saw_iend = True
        pos = chunk_end
    if not saw_iend or pos != len(data):
        fail(f"{name}: missing or trailing IEND data")
    print(f"{name}: {width}x{height}, {len(data)} bytes, CRC ok, no text metadata")
PY
pass "PNG assets: 8 files are 1080×1440 with valid CRCs and no text metadata"

# 6. README image references must resolve and use the right language set.
#    Errors report only the Markdown file and line number, never the raw target.
python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
link_re = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
bases = [
    "01-cover",
    "02-keymap-migration",
    "03-multi-host",
    "04-mobile-zsh",
]

def links(md_path):
    text = md_path.read_text(encoding="utf-8")
    refs = []
    for line_number, line in enumerate(text.splitlines(), 1):
        for raw in link_re.findall(line):
            target = raw.strip()
            if target.startswith(("http://", "https://", "mailto:", "#")):
                continue
            target = target.split("#", 1)[0]
            if target:
                refs.append((line_number, target))
    return refs

def png_refs(md_path):
    return [target for _, target in links(md_path) if target.lower().endswith(".png")]

docs = [
    (root / "README.md", links(root / "README.md")),
    (root / "README-zh.md", links(root / "README-zh.md")),
    (root / "assets" / "README.md", links(root / "assets" / "README.md")),
]

en_refs = png_refs(root / "README.md")
zh_refs = png_refs(root / "README-zh.md")
asset_refs = png_refs(root / "assets" / "README.md")

en_expected = {f"assets/{base}-en.png" for base in bases}
zh_expected = {f"assets/{base}.png" for base in bases}
if set(en_refs) != en_expected:
    fail("README.md: PNG references do not match the English set")
if set(zh_refs) != zh_expected:
    fail("README-zh.md: PNG references do not match the Chinese set")
assets_names = {Path(ref).name for ref in asset_refs}
all_names = {f"{base}-en.png" for base in bases} | {f"{base}.png" for base in bases}
if assets_names != all_names:
    fail("assets/README.md: PNG references do not match all eight files")

for md_path, refs in docs:
    rel_md = md_path.relative_to(root)
    for line_number, ref in refs:
        resolved = (md_path.parent / ref).resolve()
        if ref.lower().endswith(".png"):
            if not resolved.is_file():
                fail(f"{rel_md}:{line_number}: missing referenced image")
        elif not resolved.exists():
            fail(f"{rel_md}:{line_number}: missing referenced path")
    print(f"{rel_md}: {len(refs)} relative links resolve ({len(png_refs(md_path))} PNG refs)")
PY
pass "README image references and relative links resolve to the English and Chinese sets"

printf 'All L3 archive checks passed\n'

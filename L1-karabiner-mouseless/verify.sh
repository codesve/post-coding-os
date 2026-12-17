#!/usr/bin/env bash
# Verify the whole L1 archive: Karabiner rules, Mouseless YAML, Vimium C JSON,
# four 1080x1440 illustrations and generic secret/privacy boundaries.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

pass() { printf 'PASS: %s\n' "$*"; }
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

# 1. Karabiner TS build/verify + structure/privacy assertions.
"$root/karabiner/verify.sh"
pass "Karabiner 完整规则（JSON 解析、重建一致性、结构/行为测试）"

# 2. Mouseless YAML parse + key assertions (Ruby ships with macOS).
if ! command -v ruby >/dev/null 2>&1; then
  fail "找不到 ruby，无法解析 YAML"
fi
ruby -ryaml - "$root/mouseless/config.yaml" <<'RUBY'
path = ARGV[0]
data = YAML.load_file(path)
raise "classname mismatch" unless data["classname"] == "AppConfig"
behavior = data["behavior_configs"].first
raise "base_move_speed mismatch" unless behavior["base_move_speed"] == 5.0
raise "move_speed_multiplier mismatch" unless behavior["move_speed_multiplier"] == 3.0
raise "wheel_speed_multiplier mismatch" unless behavior["wheel_speed_multiplier"] == 4.0

grid = data["grid_configs"].first
raise "subgrid_dims mismatch" unless grid["subgrid_dims"] == [10, 3]
cells = grid["grid_defn"].map { |item| [item["num_cells_x"], item["num_cells_y"], item["callback"]] }
raise "missing 24x1 strip" unless cells.include?([24, 1, "build_cell_strings"])
raise "missing 1x30 strip" unless cells.include?([1, 30, "build_cell_strings"])
raise "missing subgrid cells" unless cells.include?([2, 1, "apply_strings_and_subgrid_to_cells"])

entries = data["keymaps"].first["entries"]
expected = {
  "move left" => "H",
  "move down" => "J",
  "move up" => "K",
  "move right" => "L",
  "left mouse button" => "Space",
  "right mouse button" => "R",
  "middle mouse button" => "E",
  "wheel up" => "M",
  "wheel down" => ",",
  "wheel left" => ".",
  "wheel right" => "/",
  "toggle free mode" => "OptionLeft tap"
}
expected.each do |key, value|
  raise "#{key} expected #{value.inspect}, got #{entries[key].inspect}" unless entries[key] == value
end

puts "mouseless YAML parsed: grid=24x1 + 1x30, subgrid=10x3, base_move_speed=5.0"
RUBY
pass "Mouseless YAML 解析与关键键位断言"

# 3. Vimium C JSON parse + structural settings assertions.
python3 - "$root/vimium-c/settings.json" <<'PY'
import json
import re
import sys
from urllib.parse import urlparse

path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    data = json.load(handle)
assert data["vimSync"] is True
assert data["keyLayout"] == 2
assert isinstance(data["searchUrl"], str) and "$s" in data["searchUrl"]
assert isinstance(data["exclusionRules"], list)
for rule in data["exclusionRules"]:
    assert isinstance(rule, dict)
    assert isinstance(rule.get("pattern"), str) and rule["pattern"]
host = urlparse(data["searchUrl"].replace("$s", "test")).hostname
assert host, "searchUrl must have a hostname"
print("vimium-c JSON parsed: vimSync=true keyLayout=2 exclusionRules=" + str(len(data["exclusionRules"])))
PY
pass "Vimium C JSON 解析与结构断言"

# 4. Four PNG assets must all be exactly 1080x1440.
python3 - "$root/assets" <<'PY'
import struct
import sys
from pathlib import Path

assets = Path(sys.argv[1])
expected = {
    "01-cover.png",
    "02-space-layer.png",
    "03-window-handoff.png",
    "04-engineering.png",
}
actual = {p.name for p in assets.glob("*.png")}
assert actual == expected, f"unexpected PNG set: {sorted(actual)}"
for name in sorted(expected):
    data = (assets / name).read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", f"{name}: not a PNG"
    width, height = struct.unpack(">II", data[16:24])
    assert (width, height) == (1080, 1440), f"{name}: {width}x{height} != 1080x1440"
    # Privacy: generated illustrations must not carry text metadata chunks.
    pos = 8
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos+4])[0]
        ctype = data[pos+4:pos+8]
        assert ctype not in {b"tEXt", b"iTXt", b"zTXt"}, f"{name}: unexpected PNG text metadata {ctype!r}"
        pos += 12 + length
    print(f"{name}: {width}x{height}, {len(data)} bytes, no text metadata")
PY
pass "四张 PNG 尺寸 1080×1440"

# 5. Privacy boundary scan for tracked text files in this directory.
python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
skipped_dirs = {"node_modules"}
text_suffixes = {".md", ".ts", ".json", ".yaml", ".yml", ".sh", ".py", ".txt"}
files = []
for path in root.rglob("*"):
    if any(part in skipped_dirs for part in path.parts):
        continue
    if path.is_file() and (path.suffix in text_suffixes or path.name == "yarn.lock"):
        files.append(path)

import os

patterns = {
    "absolute user path": re.compile(r"/(?:Users|home)/[A-Za-z0-9._-]+"),
    "home-relative path": re.compile(r"~/(?:\.config|code|projects)/"),
    "private key": re.compile(r"BEGIN [A-Z ]*PRIVATE KEY"),
    "token-like secret": re.compile(r"\b(?:gh[p|o]_|sk-[A-Za-z0-9]{16,}|AKIA[0-9A-Z]{16})"),
    "email address": re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"),
    "IPv4 address": re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b"),
}
# Private denylist terms are injected externally (env or file), never stored here.
injected_terms = []
for term in os.environ.get("L1_PRIVACY_DENYLIST", "").splitlines():
    if term.strip():
        injected_terms.append(term.strip())
denylist_file = os.environ.get("L1_PRIVACY_DENYLIST_FILE", "")
if denylist_file:
    with open(denylist_file, encoding="utf-8") as handle:
        for term in handle:
            if term.strip():
                injected_terms.append(term.strip())

violations = []
for path in files:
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
print(f"privacy scan passed: {len(files)} text files, no absolute user paths, home-relative config paths, emails, IPs, keys or tokens; injected terms checked: {len(injected_terms)}")
PY
pass "隐私边界扫描（文本文件）"

printf '全部 L1 归档检查通过\n'

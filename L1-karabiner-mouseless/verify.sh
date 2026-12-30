#!/usr/bin/env bash
# Verify the whole L1 archive: Karabiner rules, Mouseless YAML, Vimium C JSON,
# eight 1080x1440 illustrations (Chinese and English sets), README image
# references, and generic secret/privacy boundaries.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

pass() { printf 'PASS: %s\n' "$*"; }
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

# 1. Karabiner TS build/verify + structure/privacy assertions.
"$root/karabiner/verify.sh"
pass "Karabiner rules (JSON parse, rebuild consistency, structure/behavior tests)"

# 2. Mouseless YAML parse + key assertions (Ruby ships with macOS).
if ! command -v ruby >/dev/null 2>&1; then
  fail "ruby not found; cannot parse YAML"
fi
ruby -ryaml - "$root/mouseless/config.yaml" <<'RUBY'
path = ARGV[0]
data = YAML.load_file(path)
raise "classname mismatch" unless data["classname"] == "AppConfig"
app_version = data["app_version"].to_s
raise "app_version mismatch: #{app_version.inspect}" unless /\A1\.1\.0(-[0-9A-Za-z.-]+)?\z/.match?(app_version)
raise "monitor_assignment_mode mismatch" unless data["monitor_assignment_mode"] == "auto"
raise "custom_monitor_assignments must be empty" unless data["custom_monitor_assignments"] == []
raise "excluded_input_devices must be empty" unless data["excluded_input_devices"] == []

behavior = data["behavior_configs"].first
raise "base_move_speed mismatch" unless behavior["base_move_speed"] == 5.0
raise "move_speed_multiplier mismatch" unless behavior["move_speed_multiplier"] == 3.0
raise "wheel_speed_multiplier mismatch" unless behavior["wheel_speed_multiplier"] == 4.0
raise "grid_action_level mismatch" unless behavior["grid_action_level"] == "subgrid"

keyboard = data["keyboard_layout"]
raise "keyboard layout id mismatch" unless keyboard["id"] == "com.apple.keylayout.US"
raise "keyboard layout name mismatch" unless keyboard["name"] == "U.S."
code_to_char = keyboard["code_to_char"]
raise "code_to_char missing" unless code_to_char.is_a?(Hash) && !code_to_char.empty?
expected_code_to_char_keys = %w[
  ArrowDown ArrowLeft ArrowRight ArrowUp AudioVolumeUp Backquote Backslash
  Backspace BracketLeft BracketRight Comma ContextMenu Delete Digit0 Digit1
  Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 End Enter Equal
  Escape F1 F10 F11 F12 F13 F14 F15 F16 F2 F3 F4 F5 F6 F7 F8 F9 Home Insert
  IntlBackslash KeyA KeyB KeyC KeyD KeyE KeyF KeyG KeyH KeyI KeyJ KeyK KeyL
  KeyM KeyN KeyO KeyP KeyQ KeyR KeyS KeyT KeyU KeyV KeyW KeyX KeyY KeyZ
  Lang1 Lang2 Minus NumLock Numpad0 Numpad1 Numpad2 Numpad3 Numpad4 Numpad5
  Numpad6 Numpad7 Numpad8 Numpad9 NumpadAdd NumpadDecimal NumpadDivide
  NumpadEnter NumpadEqual NumpadMultiply NumpadSubtract PageDown PageUp
  Period Quote Semicolon Slash Space Tab
]
expected_code_to_char_keys.sort!
raise "expected code_to_char key table must have 101 unique keys" unless expected_code_to_char_keys.length == 101 && expected_code_to_char_keys.uniq.length == 101
missing_keys = expected_code_to_char_keys - code_to_char.keys
unexpected_keys = code_to_char.keys - expected_code_to_char_keys
unless missing_keys.empty? && unexpected_keys.empty?
  raise "code_to_char key set mismatch: missing=#{missing_keys.sort.join(',')} unexpected=#{unexpected_keys.sort.join(',')}"
end
code_to_char.each do |key, value|
  values = value.is_a?(Array) ? value : [value]
  raise "code_to_char #{key} must contain non-empty strings" unless !values.empty? && values.all? { |item| item.is_a?(String) && !item.empty? }
end
("A".."Z").each do |letter|
  raise "code_to_char Key#{letter} mismatch" unless code_to_char["Key#{letter}"] == [letter.downcase, letter]
end
raise "code_to_char Quote mismatch" unless code_to_char["Quote"] == ["'", '"']
raise "code_to_char ArrowLeft mismatch" unless code_to_char["ArrowLeft"] == "\x1C"

all_action_keys = "QWERT YUIOP ASDFG HJKL; ZXCVB NM,./"
compact_action_keys = all_action_keys.delete(" ")
raise "subgrid action keys must be 30 unique keys" unless compact_action_keys.length == 30 && compact_action_keys.chars.uniq.length == compact_action_keys.length

grids = data["grid_configs"]
raise "expected exactly two grids, got #{grids.length}" unless grids.length == 2
grids_by_name = {}
grids.each do |grid|
  grid_name = grid["name"]
  raise "duplicate grid name #{grid_name.inspect}" if grids_by_name.key?(grid_name)
  grids_by_name[grid_name] = grid
end

columns = grids_by_name["position_based_columns"]
raise "missing position_based_columns" unless columns
raise "columns subgrid_cols mismatch" unless columns["subgrid_cols"] == 10
raise "columns subgrid_rows mismatch" unless columns["subgrid_rows"] == 3
raise "columns strategy mismatch" unless columns["strategy"] == "subgrid"
raise "columns subgrid_dims should be replaced by subgrid_cols/subgrid_rows" if columns.key?("subgrid_dims")
raise "columns subgrid action keys mismatch" unless columns["subgrid_mouse_action_keys"] == all_action_keys
columns_cells = columns["grid_defn"].map { |item| [item["num_cells_x"], item["num_cells_y"], item["callback"]] }
raise "missing 24x1 strip" unless columns_cells.include?([24, 1, "build_cell_strings"])
raise "missing 1x30 strip" unless columns_cells.include?([1, 30, "build_cell_strings"])
raise "missing column subgrid cells" unless columns_cells.include?([2, 1, "apply_strings_and_subgrid_to_cells"])
raise "unexpected column grid cells" unless columns_cells.length == 3

portrait = grids_by_name["position_based_portrait"]
raise "missing position_based_portrait" unless portrait
raise "portrait subgrid_cols mismatch" unless portrait["subgrid_cols"] == 5
raise "portrait subgrid_rows mismatch" unless portrait["subgrid_rows"] == 6
raise "portrait strategy mismatch" unless portrait["strategy"] == "subgrid"
raise "portrait subgrid_dims should be replaced by subgrid_cols/subgrid_rows" if portrait.key?("subgrid_dims")
raise "portrait always_show_subgrid mismatch" unless portrait["always_show_subgrid"] == false
raise "portrait nudges_per_cell mismatch" unless portrait["nudges_per_cell"] == 4
raise "portrait hold_subgrid_key_for_nudge mismatch" unless portrait["hold_subgrid_key_for_nudge"] == true
raise "portrait subgrid action keys mismatch" unless portrait["subgrid_mouse_action_keys"] == all_action_keys
expected_portrait_layers = [
  {"border_width" => 0.0, "callback" => "build_cell_strings", "keys" => all_action_keys, "num_cells_x" => 5, "num_cells_y" => 6},
  {"border_width" => 1.0, "callback" => "build_cell_strings", "keys" => all_action_keys, "num_cells_x" => 5, "num_cells_y" => 6},
  {"border_width" => 0.0, "callback" => "apply_strings_and_subgrid_to_cells", "keys" => "", "num_cells_x" => 2, "num_cells_y" => 1}
]
raise "portrait grid_defn mismatch: #{portrait['grid_defn'].inspect}" unless portrait["grid_defn"] == expected_portrait_layers

[columns, portrait].each do |grid|
  grid["grid_defn"].each do |cell|
    next unless cell["callback"] == "build_cell_strings"
    raise "#{grid['name']} cell keys mismatch" unless cell["keys"] == all_action_keys
  end
end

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

puts "mouseless YAML parsed: v#{data['app_version']}, columns=24x1 + 1x30 (subgrid 10x3), portrait=5x6 (subgrid 5x6), monitor_assignment_mode=auto, base_move_speed=5.0"
RUBY
pass "Mouseless YAML parse, keyboard layout, dual-grid, and key mapping assertions"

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
pass "Vimium C JSON parse and structure assertions"

# 4. Eight PNG assets (Chinese originals + English set) must be exactly 1080x1440.
python3 - "$root/assets" <<'PY'
import struct
import sys
from pathlib import Path

assets = Path(sys.argv[1])
bases = [
    "01-cover",
    "02-space-layer",
    "03-window-handoff",
    "04-engineering",
]
expected = {f"{base}.png" for base in bases} | {f"{base}-en.png" for base in bases}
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
pass "PNG assets: 8 files are 1080×1440 with no text metadata"

# 5. README image references must resolve and use the right language set.
python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
link_re = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
bases = [
    "01-cover",
    "02-space-layer",
    "03-window-handoff",
    "04-engineering",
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

# 6. Privacy boundary scan for tracked text files in this directory.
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
pass "Privacy boundary scan (text files)"

printf 'All L1 archive checks passed\n'

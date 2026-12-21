#!/usr/bin/env bash
# Verify the L4 archive: privacy scan first (contents and filenames),
# archive inventory, configuration syntax and facts, typed YAML validation,
# headless Neovim navigation test, eight 1080x1440 PNGs with strict IEND
# termination, README links and English-only code/config text.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

pass() { printf 'PASS: %s\n' "$*"; }
skip() { printf 'SKIP: %s\n' "$*"; }
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

for tool in bash python3; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    fail "$tool not found; cannot verify the archive"
  fi
done

# 1. Privacy boundary scan (runs before inventory, syntax and link checks).
#    Both file contents and relative path names are scanned. Violations report
#    only a redacted file index, line number and category; matched text,
#    injected terms and filenames are never echoed. External denylist terms
#    come from L4_PRIVACY_DENYLIST, L4_PRIVACY_DENYLIST_FILE, DENYLIST or
#    DENYLIST_FILE and are never stored in this repository.
python3 - "$root" <<'PY'
import json
import os
import re
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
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
        r"(?i)(?:[\"'](?:api[_-]?key|access[_-]?token|auth[_-]?token|secret[_-]?key|client[_-]?secret|password|passwd|token)[\"']"
        r"|\b(?:api[_-]?key|access[_-]?token|auth[_-]?token|secret[_-]?key|client[_-]?secret|password|passwd|token)\b)"
        r"\s*[:=]\s*[\"']?[^\s\"',;}\]]{8,}[\"']?"
    ),
    "bearer token": re.compile(r"\bBearer\s+[A-Za-z0-9._-]{20,}"),
    "email address": re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"),
    "IPv4 address": re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b"),
}

injected_terms = []
seen_terms = set()

def normalize_key(key):
    spaced = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", key)
    return re.sub(r"[^a-z0-9]+", "_", spaced.lower()).strip("_")

def is_sensitive_key(key):
    if not isinstance(key, str):
        return False
    normalized = normalize_key(key)
    if not normalized:
        return False
    compact = normalized.replace("_", "")
    if compact in {
        "password", "passwd", "secret", "token", "apikey", "privatekey",
        "accesskey", "clientsecret", "credential", "credentials", "authorization",
    }:
        return True
    if any(part in compact for part in ("password", "passwd", "secret", "token", "credential")):
        return True
    components = set(normalized.split("_"))
    if normalized in {"auth", "oauth"} or "auth" in components:
        return True
    if "api" in components and "key" in components:
        return True
    if "private" in components and "key" in components:
        return True
    if "access" in components and "key" in components:
        return True
    if "client" in components and "secret" in components:
        return True
    return False

def has_nonempty_value(value):
    if value is None:
        return False
    if isinstance(value, str):
        return value.strip() != ""
    if isinstance(value, (list, dict)):
        return len(value) > 0
    return True

def check_denylist(value, index):
    folded = value.casefold()
    for term in injected_terms:
        if term.casefold() in folded:
            raise SystemExit(f"privacy scan failed:\ntext file #{index}: injected denylist term")

def scan_json(value, index):
    if isinstance(value, dict):
        for key, item in value.items():
            if isinstance(key, str):
                if is_sensitive_key(key) and has_nonempty_value(item):
                    raise SystemExit(f"privacy scan failed:\ntext file #{index}: credential field")
                check_denylist(key, index)
            scan_json(item, index)
    elif isinstance(value, list):
        for item in value:
            scan_json(item, index)
    elif isinstance(value, str):
        check_denylist(value, index)

def add_terms(raw):
    for line in raw.splitlines():
        for part in line.split(","):
            term = part.strip()
            if term and term not in seen_terms:
                seen_terms.add(term)
                injected_terms.append(term)

for env_name in ("L4_PRIVACY_DENYLIST", "DENYLIST"):
    add_terms(os.environ.get(env_name, ""))

for env_name in ("L4_PRIVACY_DENYLIST_FILE", "DENYLIST_FILE"):
    denylist_file = os.environ.get(env_name, "")
    if denylist_file:
        try:
            with open(denylist_file, encoding="utf-8") as handle:
                add_terms(handle.read())
        except (OSError, UnicodeDecodeError):
            fail("privacy scan could not read the external denylist file")

try:
    candidates = sorted(root.rglob("*"))
except OSError:
    fail("privacy scan could not enumerate archive files")

files = []
for path in candidates:
    try:
        is_file = path.is_file()
    except OSError:
        fail("privacy scan could not inspect an archive entry")
    if is_file and path.suffix.lower() != ".png" and path.name != ".DS_Store":
        files.append(path)

violations = []
for index, path in enumerate(files, 1):
    try:
        rel = path.relative_to(root).as_posix()
    except ValueError:
        fail(f"privacy scan: text file #{index} path error")
    for label, pattern in patterns.items():
        if pattern.search(rel):
            violations.append(f"filename #{index}: {label}")
    folded_name = rel.casefold()
    for term in injected_terms:
        if term.casefold() in folded_name:
            violations.append(f"filename #{index}: injected denylist term")
    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        fail(f"privacy scan: text file #{index} is not valid UTF-8")
    except OSError:
        fail(f"privacy scan: text file #{index} is unreadable")
    for number, line in enumerate(text.splitlines(), 1):
        for label, pattern in patterns.items():
            if pattern.search(line):
                violations.append(f"text file #{index}:{number}: {label}")
        folded = line.casefold()
        for term in injected_terms:
            if term.casefold() in folded:
                violations.append(f"text file #{index}:{number}: injected denylist term")
    if path.suffix.lower() == ".json":
        try:
            data = json.loads(text)
        except Exception:
            fail(f"privacy scan: text file #{index} is not valid JSON")
        scan_json(data, index)
if violations:
    raise SystemExit("privacy scan failed:\n" + "\n".join(violations))
print(
    f"privacy scan passed: {len(files)} text files (contents, filenames and JSON fields checked), "
    f"no absolute user paths, home-relative paths, private keys, emails, IPs or tokens; "
    f"injected terms checked: {len(injected_terms)}"
)
PY
pass "Privacy boundary scan (contents and filenames; redacted output, never echoes matches)"

for tool in luac ruby; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    fail "$tool not found; cannot verify the archive"
  fi
done

# 2. Archive inventory matches the documented file layout. Mismatch output
#    reports only counts so unexpected filenames are never echoed.
python3 - "$root" <<'PY'
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
nvim_files = [
    ".gitignore",
    ".neoconf.json",
    "LICENSE",
    "README.md",
    "init.lua",
    "lazy-lock.json",
    "lazyvim.json",
    "stylua.toml",
    "lua/config/autocmds.lua",
    "lua/config/keymaps.lua",
    "lua/config/lazy.lua",
    "lua/config/options.lua",
    "lua/config/rex_navigation.lua",
    "lua/config/vscode_keymaps.lua",
    "lua/plugins/blink.lua",
    "lua/plugins/conform.nvim.lua",
    "lua/plugins/example.lua",
    "lua/plugins/java.lua",
    "lua/plugins/lsp.lua",
    "lua/plugins/mason.nvim.lua",
    "lua/plugins/mini.icons.lua",
    "lua/plugins/nvim-lint.lua",
    "lua/plugins/nvim-treesitter.lua",
    "lua/plugins/tmux-navigator.lua",
    "tests/rex-lazyvim.lua",
    "tests/rex-navigation.lua",
]
base_files = [
    "README.md",
    "README-zh.md",
    "verify.sh",
    "assets/README.md",
    "lazygit/config.yml",
]
assets_bases = ["01-cover", "02-neovim", "03-lazygit", "04-workflow"]
png_files = [f"assets/{base}.png" for base in assets_bases]
png_files += [f"assets/{base}-en.png" for base in assets_bases]
expected = set(base_files) | {f"nvim/{name}" for name in nvim_files} | set(png_files)
try:
    entries = sorted(root.rglob("*"))
except OSError:
    fail("archive inventory could not enumerate archive files")
actual = set()
for entry in entries:
    try:
        if entry.is_file():
            actual.add(entry.relative_to(root).as_posix())
    except OSError:
        fail("archive inventory could not inspect an entry")
if actual != expected:
    missing = len(expected - actual)
    extra = len(actual - expected)
    fail(f"archive inventory mismatch: missing={missing} extra={extra}")
print(f"archive inventory: {len(nvim_files)} Neovim files, 1 Lazygit baseline, 3 root docs/scripts, 9 asset files")
PY
pass "Archive inventory matches the documented file layout"

# 3. JSON, TOML and configuration facts. Parse and IO failures report only a
#    category plus line/item numbers, never raw input, values or absolute paths.
python3 - "$root" <<'PY'
import json
import re
import sys
import tomllib
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])

def read_text(rel):
    try:
        return (root / rel).read_text(encoding="utf-8")
    except OSError:
        fail(f"{rel}: unreadable file")
    except UnicodeDecodeError:
        fail(f"{rel}: invalid UTF-8 text")

def load_json(rel):
    text = read_text(rel)
    try:
        return json.loads(text)
    except json.JSONDecodeError as exc:
        fail(f"{rel}: JSON parse failed at line {exc.lineno}, column {exc.colno}")
    except Exception as exc:
        fail(f"{rel}: JSON parse failed ({type(exc).__name__})")

lazyvim = load_json("nvim/lazyvim.json")
if not isinstance(lazyvim, dict):
    fail("nvim/lazyvim.json: expected a JSON object")
extras = lazyvim.get("extras")
expected_extras = {
    "lazyvim.plugins.extras.ai.copilot",
    "lazyvim.plugins.extras.formatting.prettier",
    "lazyvim.plugins.extras.lang.go",
    "lazyvim.plugins.extras.lang.java",
    "lazyvim.plugins.extras.lang.json",
    "lazyvim.plugins.extras.lang.markdown",
    "lazyvim.plugins.extras.lang.php",
    "lazyvim.plugins.extras.lang.prisma",
    "lazyvim.plugins.extras.lang.python",
    "lazyvim.plugins.extras.lang.rust",
    "lazyvim.plugins.extras.lang.sql",
    "lazyvim.plugins.extras.lang.tailwind",
    "lazyvim.plugins.extras.lang.toml",
    "lazyvim.plugins.extras.lang.typescript",
    "lazyvim.plugins.extras.lang.vue",
    "lazyvim.plugins.extras.lang.yaml",
    "lazyvim.plugins.extras.linting.eslint",
    "lazyvim.plugins.extras.vscode",
}
if not isinstance(extras, list) or not all(isinstance(item, str) for item in extras):
    fail("nvim/lazyvim.json: expected a list of LazyVim extra strings")
if set(extras) != expected_extras or len(extras) != 18:
    fail("nvim/lazyvim.json: expected the documented 18 LazyVim extras")
if lazyvim.get("install_version") != 8 or lazyvim.get("version") != 8:
    fail("nvim/lazyvim.json: expected install_version and version to be 8")

lock = load_json("nvim/lazy-lock.json")
if not isinstance(lock, dict) or len(lock) != 45:
    fail("nvim/lazy-lock.json: expected 45 locked plugins")
for item_index, name in enumerate(sorted(lock), 1):
    if not isinstance(name, str) or not re.fullmatch(r"[A-Za-z0-9._-]+", name):
        fail(f"nvim/lazy-lock.json: invalid lock key at item {item_index}")
    entry = lock[name]
    if not isinstance(entry, dict):
        fail(f"nvim/lazy-lock.json: invalid lock entry at item {item_index}")
    branch = entry.get("branch")
    commit = entry.get("commit")
    if not isinstance(branch, str) or not branch.strip():
        fail(f"nvim/lazy-lock.json: invalid lock entry at item {item_index}")
    if not isinstance(commit, str) or not re.fullmatch(r"[0-9a-f]{40}", commit):
        fail(f"nvim/lazy-lock.json: invalid lock entry at item {item_index}")

neoconf = load_json("nvim/.neoconf.json")
if not isinstance(neoconf, dict) or set(neoconf.keys()) != {"neodev", "neoconf"}:
    fail("nvim/.neoconf.json: expected neodev and neoconf sections")

stylua_path = root / "nvim/stylua.toml"
try:
    with stylua_path.open("rb") as handle:
        stylua = tomllib.load(handle)
except OSError:
    fail("nvim/stylua.toml: unreadable file")
except Exception as exc:
    fail(f"nvim/stylua.toml: TOML parse failed ({type(exc).__name__})")
if stylua != {"indent_type": "Spaces", "indent_width": 2, "column_width": 120}:
    fail("nvim/stylua.toml: unexpected formatter settings")

try:
    plugin_specs = sorted((root / "nvim/lua/plugins").glob("*.lua"))
    config_modules = sorted((root / "nvim/lua/config").glob("*.lua"))
    lua_files = sorted((root / "nvim").rglob("*.lua"))
except OSError:
    fail("nvim: could not enumerate Lua configuration files")
if len(plugin_specs) != 10:
    fail(f"nvim/lua/plugins: expected 10 spec files, found {len(plugin_specs)}")
if len(config_modules) != 6:
    fail(f"nvim/lua/config: expected 6 modules, found {len(config_modules)}")
if len(lua_files) != 19:
    fail(f"nvim: expected 19 Lua files, found {len(lua_files)}")

example_text = read_text("nvim/lua/plugins/example.lua")
if "if true then return {} end" not in example_text:
    fail("nvim/lua/plugins/example.lua: expected the disabled starter guard")

vscode_text = read_text("nvim/lua/config/vscode_keymaps.lua")
vscode_active = [line.strip() for line in vscode_text.splitlines() if line.strip() and not line.strip().startswith("--")]
vscode_map_count = sum(1 for line in vscode_active if re.match(r"keymap\(", line))
if vscode_map_count != 43:
    fail(f"nvim/lua/config/vscode_keymaps.lua: expected 43 keymap entries, found {vscode_map_count}")
if not any("<leader>gg" in line and "lazygit-vscode.toggle" in line for line in vscode_active):
    fail("nvim/lua/config/vscode_keymaps.lua: missing active lazygit-vscode mapping")

keymaps_text = read_text("nvim/lua/config/keymaps.lua")
keymaps_active = [line.strip() for line in keymaps_text.splitlines() if line.strip() and not line.strip().startswith("--")]
if sum(1 for line in keymaps_active if "vim.keymap.set" in line) != 1:
    fail("nvim/lua/config/keymaps.lua: expected exactly one active Glow preview mapping")
if not any(re.match(r'vim\.keymap\.set\("n",\s*"<leader>mp"', line) for line in keymaps_active):
    fail("nvim/lua/config/keymaps.lua: missing active <leader>mp keymap")
if not any(re.search(r'require\("config\.rex_navigation"\)\.setup\(\)', line) for line in keymaps_active):
    fail("nvim/lua/config/keymaps.lua: missing active Rex navigation loader")

options_text = read_text("nvim/lua/config/options.lua")
options = {}
for line in options_text.splitlines():
    stripped = line.strip()
    if not stripped or stripped.startswith("--"):
        continue
    match = re.fullmatch(r"vim\.g\.(lazyvim_[A-Za-z0-9_]+)\s*=\s*(.+)", stripped)
    if match:
        options[match.group(1)] = match.group(2).strip()
expected_options = {
    "lazyvim_php_lsp": '"intelephense"',
    "lazyvim_python_lsp": '"pyright"',
    "lazyvim_python_ruff": '"ruff"',
    "lazyvim_rust_diagnostics": '"rust-analyzer"',
    "lazyvim_eslint_auto_format": "true",
}
if options != expected_options:
    fail("nvim/lua/config/options.lua: expected the five documented global option overrides")

rex_text = read_text("nvim/lua/config/rex_navigation.lua")
rex_active = [line.strip() for line in rex_text.splitlines() if line.strip() and not line.strip().startswith("--")]
for direction in ('h = "left"', 'j = "down"', 'k = "up"', 'l = "right"'):
    if direction not in rex_text:
        fail("nvim/lua/config/rex_navigation.lua: expected the four Rex edge directions")
if not any('vim.keymap.set("n", "<C-" .. move .. ">"' in line for line in rex_active):
    fail("nvim/lua/config/rex_navigation.lua: missing active edge keymap")
print(
    "config facts: 45 locked plugins, 18 LazyVim extras, 10 plugin specs (9 active + 1 disabled example), "
    "6 config modules, 19 Lua files, 43 VS Code keymaps, 5 option overrides, 4 configured Rex directions, 1 Glow toggle"
)
PY
pass "JSON, TOML and configuration facts verified"

# 4. Lua syntax checks for every archived Lua file (errors use an index only).
lua_count=0
while IFS= read -r lua_file; do
  lua_count=$((lua_count + 1))
  if ! luac -p "$lua_file" >/dev/null 2>&1; then
    fail "Lua syntax check failed for Lua file #$lua_count"
  fi
done < <(find "$root/nvim" -type f -name '*.lua' | sort)
if [ "$lua_count" -ne 19 ]; then
  fail "expected 19 Lua files for syntax checks, found $lua_count"
fi
pass "Lua syntax checks passed for $lua_count files"

# 5. Shell syntax check.
if ! bash -n "$root/verify.sh" >/dev/null 2>&1; then
  fail "Bash syntax check failed for verify.sh"
fi
pass "Bash syntax check passed for verify.sh"

# 6. Real YAML parse plus field types and ranges for the Lazygit baseline.
#    Ruby errors are suppressed; only fixed categories are printed.
if ! yaml_summary="$(ruby -ryaml -e '
data = YAML.load_file(ARGV[0])
abort "root" unless data.is_a?(Hash)
abort "keys" unless data.keys.sort == %w[confirmOnQuit customCommands git gui refresher]
def expect_hash(value)
  abort "type" unless value.is_a?(Hash)
end
def expect_bool(value)
  abort "type" unless value == true || value == false
end
def expect_string(value, allowed = nil)
  abort "type" unless value.is_a?(String)
  abort "value" if allowed && !allowed.include?(value)
end
def expect_number(value, min, max)
  abort "type" unless value.is_a?(Integer) || value.is_a?(Float)
  abort "range" unless value >= min && value <= max
end
def expect_integer(value, min, max)
  abort "type" unless value.is_a?(Integer)
  abort "range" unless value >= min && value <= max
end
gui = data["gui"]
expect_hash(gui)
abort "keys" unless gui.keys.sort == %w[border colorScheme commitLength showFileTree showRandomTip sidePanelWidth]
expect_string(gui["colorScheme"], %w[auto dark light])
# Conservative archive restriction: upstream also accepts border "bold",
# but this validator intentionally checks only the four stock border values.
expect_string(gui["border"], %w[rounded single double hidden])
expect_bool(gui["showFileTree"])
expect_bool(gui["showRandomTip"])
expect_number(gui["sidePanelWidth"], 0.10, 0.90)
commit_length = gui["commitLength"]
expect_hash(commit_length)
abort "keys" unless commit_length.keys == ["show"]
expect_bool(commit_length["show"])
git = data["git"]
expect_hash(git)
abort "keys" unless git.keys.sort == %w[autoDetectExternalChanges autoFetch autoRefresh commit fetchAll]
%w[autoDetectExternalChanges autoFetch autoRefresh fetchAll].each { |key| expect_bool(git[key]) }
commit = git["commit"]
expect_hash(commit)
abort "keys" unless commit.keys.sort == %w[autoWrapCommitMessage autoWrapWidth signOff]
expect_bool(commit["signOff"])
expect_bool(commit["autoWrapCommitMessage"])
expect_integer(commit["autoWrapWidth"], 40, 120)
refresher = data["refresher"]
expect_hash(refresher)
abort "keys" unless refresher.keys.sort == %w[externalChangeCheckInterval fetchInterval refreshInterval]
expect_integer(refresher["refreshInterval"], 1, 3600)
expect_integer(refresher["fetchInterval"], 1, 3600)
expect_integer(refresher["externalChangeCheckInterval"], 1, 3600)
expect_bool(data["confirmOnQuit"])
abort "commands" unless data["customCommands"] == []
puts "yaml: baseline parsed and typed (5 top-level keys, sidePanelWidth numeric in range, customCommands=0)"
' "$root/lazygit/config.yml" 2>/dev/null)"; then
  fail "YAML parse or typed validation failed for lazygit/config.yml"
fi
printf '%s\n' "$yaml_summary"
pass "YAML baseline parsed and typed for lazygit/config.yml"

# `lazygit -c` merely prints the default config and does not validate a custom
# file (missing or malformed YAML can still exit 0), so it is not counted as a
# startup check. The interactive TUI startup check is a manual SKIP.
if command -v lazygit >/dev/null 2>&1; then
  skip "lazygit -c only prints default config and cannot validate custom YAML; run a full interactive startup check manually in a scratch repository"
else
  skip "lazygit CLI not found; full interactive startup check skipped (lazygit -c is not a config validator)"
fi

# 7. Headless Neovim test for the Rex edge navigation module.
if command -v nvim >/dev/null 2>&1; then
  if ! (cd "$root" && nvim --headless -u NONE -l nvim/tests/rex-navigation.lua >/dev/null 2>&1); then
    fail "Neovim headless test failed: Rex edge navigation"
  fi
  pass "Neovim headless test passed: config.keymaps maparg assertions for four keys plus Rex edge navigation (left/right directions covered)"
  skip "nvim/tests/rex-lazyvim.lua is manual only: it needs a full LazyVim runtime and REX_SESSION; an offline retest printed passed assertions while VimLeavePre saw exit value 0, but the process intermittently exited 1 for an unknown reason not yet attributed to a VimLeavePre event; unresolved and not counted as a stable pass"
else
  skip "nvim CLI not found; skipped headless Neovim test"
  skip "nvim/tests/rex-lazyvim.lua is manual only: an offline retest saw VimLeavePre exit value 0 while the process intermittently exited 1 for an unknown reason; unresolved and not counted as a stable pass"
fi

# 8. English-only check for code, configs, scripts and English docs.
python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
cjk = re.compile(r"[\u3400-\u9fff]")
try:
    entries = sorted(root.rglob("*"))
except OSError:
    fail("English-only check: could not enumerate files")
checked = 0
index = 0
for path in entries:
    try:
        is_file = path.is_file()
    except OSError:
        fail("English-only check: could not inspect a file")
    if not is_file or path.suffix.lower() == ".png" or path.name == ".DS_Store":
        continue
    index += 1
    rel = path.relative_to(root).as_posix()
    if rel == "README-zh.md":
        continue
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        fail(f"English-only check: text file #{index} is unreadable or invalid UTF-8")
    if rel == "README.md":
        # The language switch intentionally keeps the Chinese label for the Chinese guide.
        text = text.replace("[\u4e2d\u6587](README-zh.md)", "")
    if cjk.search(text):
        fail(f"English-only check: text file #{index} contains non-English text")
    checked += 1
print(f"English-only check: {checked} files (README-zh.md excluded)")
PY
pass "Code, config, script and English docs use English-only text"

# 9. Eight PNG assets must be exactly 1080x1440, carry valid chunk CRCs, have
#    no text metadata chunks and have no bytes or valid chunks after IEND.
python3 - "$root/assets" <<'PY'
import struct
import sys
import zlib
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

assets = Path(sys.argv[1])
bases = ["01-cover", "02-neovim", "03-lazygit", "04-workflow"]
expected = {f"{base}.png" for base in bases} | {f"{base}-en.png" for base in bases}
try:
    actual = {p.name for p in assets.glob("*.png")}
except OSError:
    fail("PNG assets: could not list PNG files")
if actual != expected:
    fail(f"unexpected PNG set: missing={len(expected - actual)} extra={len(actual - expected)}")
for index, name in enumerate(sorted(expected), 1):
    try:
        data = (assets / name).read_bytes()
    except OSError:
        fail(f"PNG file #{index}: unreadable")
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        fail(f"PNG file #{index}: not a PNG")
    width, height = struct.unpack(">II", data[16:24])
    if (width, height) != (1080, 1440):
        fail(f"PNG file #{index}: dimensions {width}x{height} != 1080x1440")
    pos = 8
    saw_iend = False
    while pos < len(data):
        if pos + 12 > len(data):
            fail(f"PNG file #{index}: truncated chunk header")
        length = struct.unpack(">I", data[pos:pos+4])[0]
        ctype = data[pos+4:pos+8]
        chunk_end = pos + 12 + length
        if chunk_end > len(data):
            fail(f"PNG file #{index}: truncated chunk payload")
        payload = data[pos+8:pos+8+length]
        crc_stored = struct.unpack(">I", data[pos+8+length:chunk_end])[0]
        crc_calc = zlib.crc32(ctype + payload) & 0xFFFFFFFF
        if crc_stored != crc_calc:
            fail(f"PNG file #{index}: bad chunk CRC")
        if ctype in {b"tEXt", b"iTXt", b"zTXt"}:
            fail(f"PNG file #{index}: unexpected PNG text metadata")
        if ctype == b"IEND":
            if length != 0:
                fail(f"PNG file #{index}: non-empty IEND chunk")
            saw_iend = True
            pos = chunk_end
            break
        pos = chunk_end
    if not saw_iend:
        fail(f"PNG file #{index}: missing IEND chunk")
    if pos != len(data):
        fail(f"PNG file #{index}: trailing data after IEND")
    print(f"{name}: {width}x{height}, {len(data)} bytes, CRC ok, no text metadata, no bytes after IEND")
PY
pass "PNG assets: 8 files are 1080x1440, valid CRCs, no text metadata, strict IEND end"

# 10. README image references and relative links resolve for both languages.
#     Errors report only a document index and line number, never raw targets
#     or resolved absolute paths.
python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
link_re = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
bases = ["01-cover", "02-neovim", "03-lazygit", "04-workflow"]

def read_doc(path, doc_index):
    try:
        return path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        fail(f"README links: document #{doc_index} is unreadable or invalid UTF-8")

def links(md_path, doc_index):
    text = read_doc(md_path, doc_index)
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

def png_refs(md_path, doc_index):
    return [target for _, target in links(md_path, doc_index) if target.lower().endswith(".png")]

en_md = root / "README.md"
zh_md = root / "README-zh.md"
assets_md = root / "assets" / "README.md"
docs = [
    (en_md, "README.md", links(en_md, 1)),
    (zh_md, "README-zh.md", links(zh_md, 2)),
    (assets_md, "assets/README.md", links(assets_md, 3)),
]

en_refs = png_refs(en_md, 1)
zh_refs = png_refs(zh_md, 2)
asset_refs = png_refs(assets_md, 3)
en_expected = {f"assets/{base}-en.png" for base in bases}
zh_expected = {f"assets/{base}.png" for base in bases}
if set(en_refs) != en_expected:
    fail("README links: document #1 PNG references do not match the English set")
if set(zh_refs) != zh_expected:
    fail("README links: document #2 PNG references do not match the Chinese set")
assets_names = {Path(ref).name for ref in asset_refs}
all_names = {f"{base}-en.png" for base in bases} | {f"{base}.png" for base in bases}
if assets_names != all_names:
    fail("README links: document #3 PNG references do not match all eight files")

en_targets = [target for _, target in links(en_md, 1)]
zh_targets = [target for _, target in links(zh_md, 2)]
if "README-zh.md" not in en_targets:
    fail("README links: document #1 missing language switch")
if "README.md" not in zh_targets:
    fail("README links: document #2 missing language switch")
for doc_index, md_path in ((1, en_md), (2, zh_md)):
    targets = [target for _, target in links(md_path, doc_index)]
    if "../README.md" not in targets:
        fail(f"README links: document #{doc_index} missing Part 0 link")
    if "../LICENSE" not in targets:
        fail(f"README links: document #{doc_index} missing MIT license link")

for md_path, label, refs in docs:
    doc_index = {"README.md": 1, "README-zh.md": 2, "assets/README.md": 3}[label]
    for line_number, ref in refs:
        resolved = (md_path.parent / ref).resolve()
        if ref.lower().endswith(".png"):
            if not resolved.is_file():
                fail(f"README links: document #{doc_index}:{line_number}: missing referenced image")
        elif not resolved.exists():
            fail(f"README links: document #{doc_index}:{line_number}: missing referenced path")
    print(f"{label}: {len(refs)} relative links resolve ({len(png_refs(md_path, doc_index))} PNG refs)")
PY
pass "README image references and relative links resolve to both languages"

printf 'All L4 archive checks passed\n'

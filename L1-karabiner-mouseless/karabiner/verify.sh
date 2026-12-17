#!/usr/bin/env bash
# Verify the Karabiner TypeScript rules:
# JSON parse, rebuild/compare, optional karabiner_cli lint, structural tests.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
config="$script_dir/karabiner.json"
runner="$script_dir/node_modules/.bin/tsm"
kcli="/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli"
tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/l1-karabiner-verify.XXXXXX")"
trap 'rm -rf "$tmp_dir"' EXIT

pass() { printf 'PASS: %s\n' "$*"; }
skip() { printf 'SKIP: %s\n' "$*"; }
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

[ -f "$config" ] || fail "missing $config"
[ -x "$runner" ] || fail "missing node_modules/.bin/tsm; run yarn install (or npm install) in $(basename "$script_dir")/ first"

# 1. Parse the generated config and extract rules for karabiner_cli lint.
if ! python3 - "$config" "$tmp_dir/rules.json" <<'PY'
import json
import sys

config_path, out_path = sys.argv[1], sys.argv[2]
with open(config_path, encoding="utf-8") as handle:
    data = json.load(handle)

profiles = data.get("profiles") or []
if not profiles:
    raise SystemExit("karabiner.json has no profiles")
profile = next((item for item in profiles if item.get("selected")), profiles[0])
rules = (profile.get("complex_modifications") or {}).get("rules") or []
if not rules:
    raise SystemExit("the selected profile has no complex_modifications.rules")

with open(out_path, "w", encoding="utf-8") as handle:
    json.dump({"title": "verify", "rules": rules}, handle, ensure_ascii=False, indent=2)

manipulators = sum(len(rule.get("manipulators", [])) for rule in rules)
print(f"profile={profile.get('name', '(unnamed)')} rules={len(rules)} manipulators={manipulators}")
PY
then
  fail "failed to parse karabiner.json"
fi
pass "karabiner.json JSON parse"

# 2. Rebuild the generator into a temporary directory and compare byte-for-byte.
if ! (cd "$tmp_dir" && "$runner" "$script_dir/rules.ts"); then
  fail "TypeScript generator build failed"
fi
if ! cmp -s "$config" "$tmp_dir/karabiner.json"; then
  diff -u "$config" "$tmp_dir/karabiner.json" >&2 || true
  fail "committed karabiner.json does not match generator output; run yarn build"
fi
pass "generator output matches committed karabiner.json"

# 3. Lint with karabiner_cli when available.
if [ -x "$kcli" ]; then
  if ! "$kcli" --lint-complex-modifications "$tmp_dir/rules.json" >"$tmp_dir/lint.log" 2>&1; then
    cat "$tmp_dir/lint.log" >&2
    fail "karabiner_cli lint failed"
  fi
  pass "karabiner_cli lint"
elif command -v karabiner_cli >/dev/null 2>&1; then
  if ! karabiner_cli --lint-complex-modifications "$tmp_dir/rules.json" >"$tmp_dir/lint.log" 2>&1; then
    cat "$tmp_dir/lint.log" >&2
    fail "karabiner_cli lint failed"
  fi
  pass "karabiner_cli lint"
else
  skip "karabiner_cli not found; skipping --lint-complex-modifications"
fi

# 4. Structure, mapping and privacy-boundary assertions.
python3 -B -m unittest discover -s "$script_dir/tests" -p 'test_*.py' -v
pass "Python unittest: key mappings, structure, behavior, and generic secret checks"

# 5. Helper self-test with isolated inputs for DSL utilities used by rules.ts.
if ! "$runner" "$script_dir/tests/test_utils.ts"; then
  fail "utils self-test failed"
fi
pass "utils self-test (isolated inputs for createHyperKey / createSimultaneousLayer and other DSL helpers)"

printf 'All Karabiner rules checks passed\n'

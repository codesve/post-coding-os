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

[ -f "$config" ] || fail "找不到 $config"
[ -x "$runner" ] || fail "找不到 node_modules/.bin/tsm，请先在 $(basename "$script_dir")/ 下运行 yarn install（或 npm install）"

# 1. Parse the generated config and extract rules for karabiner_cli lint.
if ! python3 - "$config" "$tmp_dir/rules.json" <<'PY'
import json
import sys

config_path, out_path = sys.argv[1], sys.argv[2]
with open(config_path, encoding="utf-8") as handle:
    data = json.load(handle)

profiles = data.get("profiles") or []
if not profiles:
    raise SystemExit("karabiner.json 没有 profiles")
profile = next((item for item in profiles if item.get("selected")), profiles[0])
rules = (profile.get("complex_modifications") or {}).get("rules") or []
if not rules:
    raise SystemExit("当前 profile 没有 complex_modifications.rules")

with open(out_path, "w", encoding="utf-8") as handle:
    json.dump({"title": "verify", "rules": rules}, handle, ensure_ascii=False, indent=2)

manipulators = sum(len(rule.get("manipulators", [])) for rule in rules)
print(f"profile={profile.get('name', '(unnamed)')} rules={len(rules)} manipulators={manipulators}")
PY
then
  fail "karabiner.json 解析失败"
fi
pass "karabiner.json JSON 解析"

# 2. Rebuild the generator into a temporary directory and compare byte-for-byte.
if ! (cd "$tmp_dir" && "$runner" "$script_dir/rules.ts"); then
  fail "TypeScript 生成器构建失败"
fi
if ! cmp -s "$config" "$tmp_dir/karabiner.json"; then
  diff -u "$config" "$tmp_dir/karabiner.json" >&2 || true
  fail "已提交的 karabiner.json 与生成器输出不一致，请运行 yarn build"
fi
pass "生成器输出与已提交 karabiner.json 一致"

# 3. Lint with karabiner_cli when available.
if [ -x "$kcli" ]; then
  if ! "$kcli" --lint-complex-modifications "$tmp_dir/rules.json" >"$tmp_dir/lint.log" 2>&1; then
    cat "$tmp_dir/lint.log" >&2
    fail "karabiner_cli lint 未通过"
  fi
  pass "karabiner_cli lint"
elif command -v karabiner_cli >/dev/null 2>&1; then
  if ! karabiner_cli --lint-complex-modifications "$tmp_dir/rules.json" >"$tmp_dir/lint.log" 2>&1; then
    cat "$tmp_dir/lint.log" >&2
    fail "karabiner_cli lint 未通过"
  fi
  pass "karabiner_cli lint"
else
  skip "未找到 karabiner_cli，跳过 --lint-complex-modifications"
fi

# 4. Structure, mapping and privacy-boundary assertions.
python3 -B -m unittest discover -s "$script_dir/tests" -p 'test_*.py' -v
pass "Python unittest: 关键映射、结构、行为与通用秘密检查"

# 5. Helper self-test with isolated inputs for DSL utilities used by rules.ts.
if ! "$runner" "$script_dir/tests/test_utils.ts"; then
  fail "utils 自测失败"
fi
pass "utils 自测（隔离输入验证 createHyperKey / createSimultaneousLayer 等 DSL 辅助）"

printf '全部 Karabiner 规则检查通过\n'

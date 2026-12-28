#!/usr/bin/env bash
# Verify the L5 archive: privacy scan first (contents, filenames and JSON keys),
# archive inventory, JSON/YAML validation, Python template compile and offline
# unit checks, eight 1080x1440 PNGs with strict IEND termination, README links
# and English-only code/config/docs.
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
#    Contents and relative path names are scanned. Violations report only a
#    redacted file index, line number and category; matched text, injected
#    terms and filenames are never echoed. Loopback literals are allowed
#    because the local endpoint contract is loopback-only; non-loopback IPv4
#    and IPv6 addresses are rejected. External denylist terms come from
#    L5_PRIVACY_DENYLIST, L5_PRIVACY_DENYLIST_FILE, DENYLIST or DENYLIST_FILE.
python3 - "$root" <<'PY'
import ipaddress
import json
import os
import re
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
ipv4_re = re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b")
# Matches compressed and full IPv6 candidates; each candidate is parsed with
# ipaddress so timestamps such as 00:00:00 are ignored as invalid.
ipv6_re = re.compile(r"(?<![A-Za-z0-9_:])(?:[0-9A-Fa-f]{0,4}:){2,}[0-9A-Fa-f]{0,4}(?![A-Za-z0-9_:])")
patterns = {
    "absolute user path": re.compile(r"/(?:Users|home)/[A-Za-z0-9._-]+"),
    "home-relative private path": re.compile(r"~/(?:\.config|code|projects|\.orca|\.ssh|\.aws|\.local)/"),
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

def reject_duplicate_keys(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate key")
        result[key] = value
    return result

def reject_constant(_value):
    raise ValueError("non-finite constant")

def load_strict_json(text):
    return json.loads(text, object_pairs_hook=reject_duplicate_keys, parse_constant=reject_constant)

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

for env_name in ("L5_PRIVACY_DENYLIST", "DENYLIST"):
    add_terms(os.environ.get(env_name, ""))

for env_name in ("L5_PRIVACY_DENYLIST_FILE", "DENYLIST_FILE"):
    denylist_file = os.environ.get(env_name, "")
    if denylist_file:
        try:
            if os.path.islink(denylist_file):
                fail("privacy scan external denylist file must not be a symlink")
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
        is_symlink = path.is_symlink()
        is_file = path.is_file()
    except OSError:
        fail("privacy scan could not inspect an archive entry")
    if is_symlink:
        continue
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
    for match in ipv4_re.findall(rel):
        try:
            if not ipaddress.ip_address(match).is_loopback:
                violations.append(f"filename #{index}: non-loopback IPv4 address")
        except ValueError:
            pass
    for match in ipv6_re.findall(rel):
        try:
            parsed = ipaddress.ip_address(match)
            if parsed.version == 6 and not parsed.is_loopback:
                violations.append(f"filename #{index}: non-loopback IPv6 address")
        except ValueError:
            pass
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
        for match in ipv4_re.findall(line):
            try:
                if not ipaddress.ip_address(match).is_loopback:
                    violations.append(f"text file #{index}:{number}: non-loopback IPv4 address")
            except ValueError:
                pass
        for match in ipv6_re.findall(line):
            try:
                parsed = ipaddress.ip_address(match)
                if parsed.version == 6 and not parsed.is_loopback:
                    violations.append(f"text file #{index}:{number}: non-loopback IPv6 address")
            except ValueError:
                pass
        folded = line.casefold()
        for term in injected_terms:
            if term.casefold() in folded:
                violations.append(f"text file #{index}:{number}: injected denylist term")
    if path.suffix.lower() == ".json":
        try:
            data = load_strict_json(text)
        except Exception:
            fail(f"privacy scan: text file #{index} is not valid strict JSON")
        scan_json(data, index)
if violations:
    raise SystemExit("privacy scan failed:\n" + "\n".join(violations))
print(
    f"privacy scan passed: {len(files)} text files (contents, filenames and JSON fields checked); "
    f"loopback literals allowed, no private paths/emails/tokens/non-loopback IPs; "
    f"injected terms checked: {len(injected_terms)}"
)
PY
pass "Privacy boundary scan (contents, filenames and JSON fields; redacted output, never echoes matches)"

if ! command -v ruby >/dev/null 2>&1; then
  fail "ruby not found; cannot verify the archive YAML"
fi

# 2. Archive inventory matches the documented file layout. Mismatch output
#    reports only counts so unexpected filenames are never echoed.
python3 - "$root" <<'PY'
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
root_files = ["README.md", "README-zh.md", "verify.sh"]
example_files = [
    "examples/README.md",
    "examples/cooldown.example.json",
    "examples/routing-matrix.example.yaml",
    "examples/qwen4-batch.example.py",
]
assets_bases = ["01-cover", "02-routing", "03-cooldown", "04-workflow"]
asset_files = ["assets/README.md"]
asset_files += [f"assets/{base}.png" for base in assets_bases]
asset_files += [f"assets/{base}-en.png" for base in assets_bases]
expected = set(root_files) | set(example_files) | set(asset_files)
try:
    entries = sorted(root.rglob("*"))
except OSError:
    fail("archive inventory could not enumerate archive files")
actual = set()
symlink_count = 0
for entry in entries:
    try:
        if entry.is_symlink():
            symlink_count += 1
            continue
        if entry.is_file():
            actual.add(entry.relative_to(root).as_posix())
    except OSError:
        fail("archive inventory could not inspect an entry")
if symlink_count:
    fail(f"archive inventory contains symlink entries: count={symlink_count}")
if actual != expected:
    missing = len(expected - actual)
    extra = len(actual - expected)
    fail(f"archive inventory mismatch: missing={missing} extra={extra}")
if (root / "verify.sh").stat().st_mode & 0o111 == 0:
    fail("verify.sh is not executable")
print(
    f"archive inventory: {len(root_files)} root docs/scripts, {len(example_files)} example files, "
    f"{len(asset_files)} asset files ({len(asset_files) - 1} PNGs)"
)
PY
pass "Archive inventory matches the documented 16-file layout"

# 3. JSON and YAML schema validation. Parse and IO failures report only a
#    category plus line/item numbers, never raw input, values or paths.
python3 - "$root" <<'PY'
import json
import re
import sys
from datetime import datetime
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

def reject_duplicate_keys(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate key")
        result[key] = value
    return result

def reject_constant(_value):
    raise ValueError("non-finite constant")

def load_strict_json(text):
    return json.loads(text, object_pairs_hook=reject_duplicate_keys, parse_constant=reject_constant)

timestamp_re = re.compile(
    r"^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,9}))?Z$"
)

def parse_timestamp(value):
    if not isinstance(value, str):
        return None
    match = timestamp_re.fullmatch(value)
    if match is None:
        return None
    year, month, day, hour, minute, second, fraction = match.groups()
    nanos = (fraction or "").ljust(9, "0")
    try:
        whole_seconds = datetime(
            int(year), int(month), int(day), int(hour), int(minute), int(second)
        )
    except ValueError:
        return None
    return (whole_seconds, nanos)

try:
    cooldown = load_strict_json(read_text("examples/cooldown.example.json"))
except Exception:
    fail("examples/cooldown.example.json: strict JSON parse failed")
if not isinstance(cooldown, dict):
    fail("examples/cooldown.example.json: expected a JSON object")
expected_channels = {"local-qwen4", "pi-openai", "pi-google", "agy-claude"}
if set(cooldown.keys()) != expected_channels or len(cooldown) != 4:
    fail("examples/cooldown.example.json: expected four documented example channel entries")
allowed_fields = {"status", "resume_at", "updated_at", "check_at", "reason"}
allowed_status = {"available", "cooling", "exhausted"}
expected_status = {
    "local-qwen4": "available",
    "pi-openai": "exhausted",
    "pi-google": "exhausted",
    "agy-claude": "cooling",
}
expected_reasons = {
    "local-qwen4": "loopback_resident",
    "pi-openai": "grant_exhausted",
    "pi-google": "prepaid_overdraft_http_402",
    "agy-claude": "rate_limit_backoff",
}
seen_status = set()
for channel_index, (channel, state) in enumerate(sorted(cooldown.items()), 1):
    if not isinstance(channel, str) or not re.fullmatch(r"[a-z][a-z0-9-]{2,30}", channel):
        fail(f"examples/cooldown.example.json: invalid channel key at entry {channel_index}")
    if not isinstance(state, dict) or not set(state).issubset(allowed_fields):
        fail(f"examples/cooldown.example.json: invalid fields at entry {channel_index}")
    status = state.get("status")
    if not isinstance(status, str) or status not in allowed_status:
        fail(f"examples/cooldown.example.json: invalid status at entry {channel_index}")
    if status != expected_status[channel]:
        fail(f"examples/cooldown.example.json: unexpected status for documented channel at entry {channel_index}")
    seen_status.add(status)
    if not parse_timestamp(state.get("updated_at")):
        fail(f"examples/cooldown.example.json: invalid updated_at at entry {channel_index}")
    if "resume_at" not in state:
        fail(f"examples/cooldown.example.json: missing explicit resume_at at entry {channel_index}")
    resume_dt = None
    if state["resume_at"] is not None:
        resume_dt = parse_timestamp(state["resume_at"])
        if resume_dt is None:
            fail(f"examples/cooldown.example.json: invalid resume_at at entry {channel_index}")
    if "check_at" in state:
        check_dt = parse_timestamp(state["check_at"])
        if check_dt is None:
            fail(f"examples/cooldown.example.json: invalid check_at at entry {channel_index}")
        if resume_dt is None:
            fail(f"examples/cooldown.example.json: check_at requires resume_at at entry {channel_index}")
        if check_dt < resume_dt:
            fail(f"examples/cooldown.example.json: check_at before resume_at at entry {channel_index}")
    if "reason" in state:
        reason = state["reason"]
        if not isinstance(reason, str) or not re.fullmatch(r"[a-z][a-z0-9_]{2,48}", reason):
            fail(f"examples/cooldown.example.json: invalid reason at entry {channel_index}")
        if reason != expected_reasons[channel]:
            fail(f"examples/cooldown.example.json: unexpected reason for documented channel at entry {channel_index}")
    else:
        fail(f"examples/cooldown.example.json: missing reason at entry {channel_index}")
    if channel in {"local-qwen4", "pi-openai", "pi-google"}:
        if state.get("resume_at") is not None:
            fail(f"examples/cooldown.example.json: expected null resume guard at entry {channel_index}")
    elif channel == "agy-claude":
        if resume_dt is None:
            fail(f"examples/cooldown.example.json: timed resume requires resume_at at entry {channel_index}")
if seen_status != allowed_status:
    fail("examples/cooldown.example.json: example must cover all three normalized states")
print("json: cooldown example parsed strictly; 4 documented channels, explicit resume_at keys, 3 states, null-resume guards, timed resume and nanosecond timestamps verified")
PY
pass "JSON cooldown schema and state coverage verified"

if ! yaml_summary="$(ruby -ryaml -e '
begin
  text = File.read(ARGV[0])
  stream = Psych.parse_stream(text)
  abort "yaml_docs" unless stream.children.length == 1

  def check_yaml_node(node)
    if node.is_a?(Psych::Nodes::Mapping)
      seen = {}
      node.children.each_slice(2) do |key_node, value_node|
        abort "yaml_dup" unless key_node.is_a?(Psych::Nodes::Scalar)
        key = key_node.value
        abort "yaml_dup" if seen[key]
        seen[key] = true
        check_yaml_node(value_node)
      end
    elsif node.is_a?(Psych::Nodes::Alias)
      abort "yaml_alias"
    elsif node.is_a?(Psych::Nodes::Sequence) || node.is_a?(Psych::Nodes::Document) || node.is_a?(Psych::Nodes::Stream)
      node.children.each { |child| check_yaml_node(child) }
    end
  end

  check_yaml_node(stream.children.first)
  data = YAML.safe_load(text, permitted_classes: [], permitted_symbols: [], aliases: false)
rescue SystemExit
  raise
rescue Exception
  abort "yaml_parse"
end
abort "root" unless data.is_a?(Hash)
abort "keys" unless data.keys.sort == %w[policy routes templates version]
abort "version" unless data["version"].is_a?(Integer) && data["version"] == 1
policy = data["policy"]
abort "policy" unless policy.is_a?(Hash)
abort "policy_keys" unless policy.keys.sort == %w[automations_switched_to_pi_deepseek coding_worker_max_per_bot colab_status ephemeral_builder_shape ephemeral_builder_status fail_closed high_frequency_fallback_after_failed_rounds high_frequency_fallback_when_primary_sleeps linux_heavy_build_concurrency_max max_cloud_retries qwen4_batch_status read_only_research_review_unlimited require_cross_family_review]
abort "policy_bool" unless policy["fail_closed"] == true && policy["read_only_research_review_unlimited"] == true && policy["require_cross_family_review"] == true
abort "policy_retries" unless policy["max_cloud_retries"].is_a?(Integer) && policy["max_cloud_retries"] == 0
abort "policy_workers" unless policy["coding_worker_max_per_bot"].is_a?(Integer) && policy["coding_worker_max_per_bot"] == 5
abort "policy_heavy" unless policy["linux_heavy_build_concurrency_max"].is_a?(Integer) && policy["linux_heavy_build_concurrency_max"] == 2
abort "policy_automation" unless policy["automations_switched_to_pi_deepseek"].is_a?(Integer) && policy["automations_switched_to_pi_deepseek"] == 17
abort "policy_failed_rounds" unless policy["high_frequency_fallback_after_failed_rounds"].is_a?(Integer) && policy["high_frequency_fallback_after_failed_rounds"] == 2
abort "policy_fallback" unless policy["high_frequency_fallback_when_primary_sleeps"] == "deepseek-cloud"
abort "policy_builder_shape" unless policy["ephemeral_builder_shape"] == "e2-standard-4"
abort "policy_builder_status" unless policy["ephemeral_builder_status"] == "deployment-accepted-stop-after-use"
abort "policy_colab" unless policy["colab_status"] == "reserved-not-in-production"
abort "policy_batch" unless policy["qwen4_batch_status"] == "accepted-not-in-production"
routes = data["routes"]
abort "routes" unless routes.is_a?(Array) && routes.length == 7
targets = %w[local-qwen4 pi-deepseek codex-astra cross-family-gpt-gemini linux-resident-build colab-gpu-tpu]
allowed_fallbacks = targets + %w[stop agy-gemini-helium-high agy-gemini-4-neon-xhigh agy-claude-opus-5-5-high ephemeral-e2-standard-4-on-demand]
allowed_privacy = %w[private public]
allowed_complexity = %w[low medium high]
allowed_route_status = %w[active reserved-not-in-production]
allowed_task_kind = %w[private-light-inspection public-high-frequency-cloud-fallback routine-automation complex-implementation independent-review heavy-build reserved-gpu-evaluation]
seen_ids = {}
seen_matches = {}
expected = {
  "local-resident" => ["active", "local-qwen4", "splash-1.8.0-qwen4-35b-dflash2-loopback", false, "required-field-checks", "stop", "stop", "stop", "private", "low", false, false, "private-light-inspection"],
  "public-high-frequency" => ["active", "pi-deepseek", "pi-opencode-go-deepseek-v4.1-flash-high", true, "tests-and-diff", "pi-deepseek", "pi-deepseek", "pi-deepseek", "public", "low", false, false, "public-high-frequency-cloud-fallback"],
  "routine-automation" => ["active", "pi-deepseek", "pi-opencode-go-deepseek-v4.1-flash-high", true, "tests-and-diff", "agy-gemini-helium-high", "pi-deepseek", "agy-gemini-helium-high", "public", "medium", false, false, "routine-automation"],
  "complex-design" => ["active", "codex-astra", "codex-gpt-6.3-astra-high-fast-disabled", true, "cross-family-gpt-gemini", "agy-gemini-4-neon-xhigh", "agy-gemini-4-neon-xhigh", "agy-gemini-4-neon-xhigh", "public", "high", false, false, "complex-implementation"],
  "cross-family-review" => ["active", "cross-family-gpt-gemini", "gpt-6.3-astra-xhigh-plus-gemini-4-neon-xhigh", true, "independent-cross-family", "agy-claude-opus-5-5-high", "agy-claude-opus-5-5-high", "agy-claude-opus-5-5-high", "public", "high", false, false, "independent-review"],
  "heavy-build" => ["active", "linux-resident-build", "concurrency-cap-2-plus-e2-standard-4-ephemeral-builder", false, "docker-postgres-playwright-integration-tests", "ephemeral-e2-standard-4-on-demand", "ephemeral-e2-standard-4-on-demand", "ephemeral-e2-standard-4-on-demand", "public", "high", true, false, "heavy-build"],
  "colab-reserved" => ["reserved-not-in-production", "colab-gpu-tpu", "google-colab-cli-0.8.0-no-active-sessions", true, "manual-approval-if-adopted", "stop", "stop", "stop", "public", "high", true, true, "reserved-gpu-evaluation"],
}
routes.each do |route|
  abort "route_type" unless route.is_a?(Hash)
  abort "route_keys" unless route.keys.sort == %w[cooldown_check fallback id match model_shape on_host_sleep on_two_failures review status target]
  id = route["id"]
  abort "route_id" unless id.is_a?(String) && !seen_ids[id]
  seen_ids[id] = true
  abort "route_status" unless allowed_route_status.include?(route["status"])
  abort "route_target" unless targets.include?(route["target"])
  abort "route_fallback" unless allowed_fallbacks.include?(route["fallback"])
  abort "route_on_two" unless allowed_fallbacks.include?(route["on_two_failures"])
  abort "route_on_sleep" unless allowed_fallbacks.include?(route["on_host_sleep"])
  abort "route_cooldown" unless route["cooldown_check"] == true || route["cooldown_check"] == false
  abort "route_review" unless route["review"].is_a?(String) && !route["review"].empty?
  abort "route_shape" unless route["model_shape"].is_a?(String) && !route["model_shape"].empty?
  abort "inactive_provider" if route["model_shape"].include?("pi-google") || route["model_shape"].include?("colab-production") || route["target"].include?("pi-google") || route["target"].include?("colab-production")
  match = route["match"]
  abort "match_type" unless match.is_a?(Hash)
  abort "match_keys" unless match.keys.sort == %w[batch complexity needs_gpu privacy task_kind]
  abort "match_bool" unless (match["batch"] == true || match["batch"] == false) && (match["needs_gpu"] == true || match["needs_gpu"] == false)
  abort "match_privacy" unless allowed_privacy.include?(match["privacy"])
  abort "match_complexity" unless allowed_complexity.include?(match["complexity"])
  abort "match_task_kind" unless allowed_task_kind.include?(match["task_kind"])
  match_key = [match["privacy"], match["complexity"], match["batch"], match["needs_gpu"], match["task_kind"]]
  abort "match_duplicate" if seen_matches[match_key]
  seen_matches[match_key] = true
  spec = expected[id]
  abort "route_unknown" unless spec
  actual = [route["status"], route["target"], route["model_shape"], route["cooldown_check"], route["review"], route["on_two_failures"], route["on_host_sleep"], route["fallback"], match["privacy"], match["complexity"], match["batch"], match["needs_gpu"], match["task_kind"]]
  abort "route_facts" unless actual == spec
  if match["privacy"] == "private"
    abort "private_route_must_stay_local" unless route["target"] == "local-qwen4" && route["cooldown_check"] == false && route["on_two_failures"] == "stop" && route["on_host_sleep"] == "stop" && route["fallback"] == "stop"
  end
  if id == "public-high-frequency"
    abort "public_high_frequency_needs_cooldown" unless match["privacy"] == "public" && route["cooldown_check"] == true && route["on_two_failures"] == "pi-deepseek" && route["on_host_sleep"] == "pi-deepseek"
  end
end
abort "route_missing" unless seen_ids.length == 7
templates = data["templates"]
abort "templates_type" unless templates.is_a?(Hash) && templates.keys == ["qwen4-batch"]
batch = templates["qwen4-batch"]
abort "template_type" unless batch.is_a?(Hash)
abort "template_keys" unless batch.keys.sort == %w[actual_local_load evidence role status]
abort "template_values" unless batch["status"] == "accepted-not-in-production" && batch["evidence"] == "one-acceptance-test-per-machine" && batch["role"] == "optional-loopback-batch-reference" && batch["actual_local_load"] == "pi-agent-direct-dispatch"
puts "yaml: routing matrix parsed strictly (single document, duplicate keys rejected, integer version 1, 13 policy keys, 7 routes with unique task_kind matches, locked model shapes, private-route stop semantics, reserved status and templates.qwen4-batch verified)"
' "$root/examples/routing-matrix.example.yaml" 2>/dev/null)"; then
  fail "YAML parse or typed validation failed for examples/routing-matrix.example.yaml"
fi
printf '%s\n' "$yaml_summary"
pass "YAML routing matrix parsed and typed"

# 4. Shell syntax and Python template syntax + offline unit checks.
if ! bash -n "$root/verify.sh" >/dev/null 2>&1; then
  fail "Bash syntax check failed for verify.sh"
fi
pass "Bash syntax check passed for verify.sh"

python3 - "$root" <<'PY'
import argparse
import ast
import importlib.util
import json
import re
import sys
import warnings
sys.dont_write_bytecode = True
from pathlib import Path
from urllib.error import URLError

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])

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

def expression_is_empty(node):
    if node is None:
        return True
    if isinstance(node, ast.Constant):
        value = node.value
        if value is None:
            return True
        if isinstance(value, (str, bytes)) and len(value) == 0:
            return True
        return False
    if isinstance(node, (ast.List, ast.Tuple, ast.Set)) and not node.elts:
        return True
    if isinstance(node, ast.Dict) and not node.keys:
        return True
    return False

def target_names(target):
    names = []
    if isinstance(target, ast.Name):
        names.append(target.id)
    elif isinstance(target, ast.Attribute):
        names.append(target.attr)
    elif isinstance(target, ast.Subscript):
        slice_node = target.slice
        if isinstance(slice_node, ast.Constant) and isinstance(slice_node.value, str):
            names.append(slice_node.value)
    elif isinstance(target, (ast.Tuple, ast.List)):
        for child in target.elts:
            names.extend(target_names(child))
    return names

def check_argument_defaults(arguments, file_index):
    positional = list(getattr(arguments, "posonlyargs", [])) + list(arguments.args)
    defaults = list(arguments.defaults)
    if defaults:
        offset = len(positional) - len(defaults)
        for argument, default in zip(positional[offset:], defaults):
            if is_sensitive_key(argument.arg) and not expression_is_empty(default):
                fail(f"Python template file #{file_index}: sensitive default value")
    for argument, default in zip(arguments.kwonlyargs, arguments.kw_defaults):
        if default is not None and is_sensitive_key(argument.arg) and not expression_is_empty(default):
            fail(f"Python template file #{file_index}: sensitive default value")

def reject_sensitive_ast(tree, file_index):
    for node in ast.walk(tree):
        if isinstance(node, (ast.Assign, ast.AnnAssign, ast.AugAssign)):
            if isinstance(node, ast.Assign):
                targets = node.targets
            else:
                targets = [node.target]
            if expression_is_empty(node.value):
                continue
            for target in targets:
                for name in target_names(target):
                    if is_sensitive_key(name):
                        fail(f"Python template file #{file_index}: sensitive assignment")
        elif isinstance(node, ast.NamedExpr):
            if not expression_is_empty(node.value):
                for name in target_names(node.target):
                    if is_sensitive_key(name):
                        fail(f"Python template file #{file_index}: sensitive assignment")
        elif isinstance(node, ast.Dict):
            for key_node, value_node in zip(node.keys, node.values):
                if isinstance(key_node, ast.Constant) and isinstance(key_node.value, str):
                    if is_sensitive_key(key_node.value) and not expression_is_empty(value_node):
                        fail(f"Python template file #{file_index}: sensitive key assignment")
        elif isinstance(node, ast.Call):
            for keyword in node.keywords:
                if keyword.arg is not None and is_sensitive_key(keyword.arg) and not expression_is_empty(keyword.value):
                    fail(f"Python template file #{file_index}: sensitive keyword assignment")
        elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda)):
            check_argument_defaults(node.args, file_index)

python_files = sorted(root.rglob("*.py"))
if not python_files:
    fail("Python template check failed: no Python file found")
for file_index, template in enumerate(python_files, 1):
    try:
        source = template.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        fail(f"Python template file #{file_index}: unreadable or invalid UTF-8")
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error")
            tree = ast.parse(source, filename="<template>")
            compile(source, "<template>", "exec")
    except SyntaxWarning:
        fail(f"Python template file #{file_index}: syntax warning treated as error")
    except SyntaxError:
        fail(f"Python template file #{file_index}: syntax error")
    except (Warning, Exception):
        fail(f"Python template file #{file_index}: compile check failed")
    reject_sensitive_ast(tree, file_index)

template = root / "examples" / "qwen4-batch.example.py"
if not template.is_file():
    fail("Python template check failed: batch template missing")
spec = importlib.util.spec_from_file_location("qwen4_batch_example", template)
if spec is None or spec.loader is None:
    fail("Could not load Python batch template for offline checks")
module = importlib.util.module_from_spec(spec)
try:
    with warnings.catch_warnings():
        warnings.simplefilter("error")
        spec.loader.exec_module(module)
except (Warning, Exception):
    fail("Python template import failed")

expected_endpoint = "http://127.0.0.1:8002/v1/chat/completions"
try:
    if module.loopback_endpoint(expected_endpoint) != expected_endpoint:
        fail("loopback guard did not normalize the loopback endpoint")
    if module.loopback_endpoint("http://localhost:8002/v1") != "http://127.0.0.1:8002/v1":
        fail("loopback guard did not normalize localhost")
    if module.loopback_endpoint("http://[::1]:8002/v1") != "http://[::1]:8002/v1":
        fail("loopback guard did not accept IPv6 loopback")
except argparse.ArgumentTypeError:
    fail("loopback guard rejected a valid loopback endpoint")
for rejected in (
    "http://not-loopback.invalid:8002/v1",
    "https://not-loopback.invalid/v1",
    "http://127.0.0.1:8002/v1?debug=1",
    "http://127.0.0.1:8002/v1#fragment",
):
    try:
        module.loopback_endpoint(rejected)
    except argparse.ArgumentTypeError:
        pass
    else:
        fail("loopback guard accepted a non-loopback or malformed endpoint")

result, error = module.parse_model_object('{"topic":"ok"}', {"topic"})
if error is not None or result != {"topic": "ok"}:
    fail("strict JSON parser rejected a valid object")
for payload, expected_error in (
    ('{"topic": NaN}', "invalid_json"),
    ('{"topic": Infinity}', "invalid_json"),
    ('{"topic": -Infinity}', "invalid_json"),
    ('{"topic": 1e999}', "invalid_json"),
    ('{"topic":"ok","topic":"bad"}', "invalid_json"),
    ('["topic"]', "expected_object"),
    ('{"other":"ok"}', "missing_required_keys"),
):
    result, error = module.parse_model_object(payload, {"topic"})
    if result is not None or error != expected_error:
        fail("strict JSON parser returned an unexpected result")

class FakeResponse:
    def __init__(self, payload):
        self.payload = payload
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def read(self):
        return self.payload

class FakeOpener:
    def __init__(self, responses):
        self.responses = list(responses)
        self.calls = []
    def open(self, request, timeout=None):
        self.calls.append((request, timeout))
        item = self.responses.pop(0)
        if isinstance(item, Exception):
            raise item
        return FakeResponse(item)

def envelope(content):
    return json.dumps({"choices": [{"message": {"content": content}}]}).encode("utf-8")

fake = FakeOpener([envelope("not json"), envelope('{"topic":"ok"}')])
row = module.extract(expected_endpoint, "local-model", "Extract topic.", 1.0, {"topic"}, ("row-1", "hello"), opener=fake)
if len(fake.calls) != 2 or not row["ok"] or row["effort"] != "low" or row["result"] != {"topic": "ok"}:
    fail("content-quality retry check failed")
first_body = json.loads(fake.calls[0][0].data)
second_body = json.loads(fake.calls[1][0].data)
if (
    first_body.get("reasoning_effort") != "none"
    or second_body.get("reasoning_effort") != "low"
    or first_body.get("response_format") != {"type": "json_object"}
    or first_body.get("temperature") != 0
    or first_body.get("stream") is not False
):
    fail("request contract check failed")

transport_fake = FakeOpener([URLError(TimeoutError())])
row = module.extract(expected_endpoint, "local-model", "Extract topic.", 1.0, {"topic"}, ("row-2", "hello"), opener=transport_fake)
if len(transport_fake.calls) != 1 or row["ok"] or row["error"] != "timeout" or row["effort"] != "none":
    fail("transport no-retry check failed")

dup_outer = (
    '{"choices":[{"message":{"content":' + json.dumps('{"topic":"ok"}') + '}}],'
    '"choices":[{"message":{"content":' + json.dumps('{"topic":"bad"}') + '}}]}'
).encode("utf-8")
dup_nested = (
    '{"choices":[{"message":{"content":' + json.dumps('{"topic":"ok"}')
    + ',"content":' + json.dumps('{"topic":"bad"}') + '}}]}'
).encode("utf-8")
for duplicate_payload in (dup_outer, dup_nested):
    dup_fake = FakeOpener([duplicate_payload, envelope('{"topic":"ok"}')])
    row = module.extract(expected_endpoint, "local-model", "Extract topic.", 1.0, {"topic"}, ("row-3", "hello"), opener=dup_fake)
    if len(dup_fake.calls) != 2 or not row["ok"] or row["effort"] != "low" or row["result"] != {"topic": "ok"}:
        fail("duplicate response key rejection check failed")

try:
    module.run_batch([], expected_endpoint, "local-model", "prompt", 1.0, set(), 6)
except ValueError:
    pass
else:
    fail("concurrency bound check failed")
print("python template: syntax ok; warnings-as-errors, AST sensitive assignment/default scan, loopback guard, strict JSON (including duplicate keys) and retry contract verified offline")

PY
pass "Python batch template syntax and offline unit checks passed"

# 5. English-only check for code, configs, scripts and English docs.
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
        text = text.replace("[\u4e2d\u6587](README-zh.md)", "")
    if cjk.search(text):
        fail(f"English-only check: text file #{index} contains non-English text")
    checked += 1
print(f"English-only check: {checked} files (README-zh.md excluded)")
PY
pass "Code, config, scripts and English docs use English-only text"

# 6. Eight PNG assets must be exactly 1080x1440, carry valid chunk CRCs, have
#    no text metadata chunks and have no bytes or valid chunks after IEND.
python3 - "$root/assets" <<'PY'
import struct
import sys
import zlib
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

assets = Path(sys.argv[1])
bases = ["01-cover", "02-routing", "03-cooldown", "04-workflow"]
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

# 7. README image references, relative links and cross-language reference
#    consistency. Errors report only a document index and line number.
python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

def fail(message):
    raise SystemExit(f"FAIL: {message}")

root = Path(sys.argv[1])
link_re = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
bases = ["01-cover", "02-routing", "03-cooldown", "04-workflow"]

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
examples_md = root / "examples" / "README.md"
docs = [
    (en_md, "README.md", 1),
    (zh_md, "README-zh.md", 2),
    (assets_md, "assets/README.md", 3),
    (examples_md, "examples/README.md", 4),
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
required_local = {
    "../README.md",
    "../LICENSE",
    "verify.sh",
    "examples/README.md",
    "examples/cooldown.example.json",
    "examples/routing-matrix.example.yaml",
    "examples/qwen4-batch.example.py",
}
for doc_index, targets in ((1, en_targets), (2, zh_targets)):
    if not required_local.issubset(set(targets)):
        fail(f"README links: document #{doc_index} missing required local reference")
examples_targets = [target for _, target in links(examples_md, 4)]
required_examples = {
    "../README.md",
    "../README-zh.md",
    "cooldown.example.json",
    "routing-matrix.example.yaml",
    "qwen4-batch.example.py",
}
if not required_examples.issubset(set(examples_targets)):
    fail("README links: document #4 missing required local reference")
en_common = {t for t in en_targets if not t.lower().endswith(".png") and t not in {"README.md", "README-zh.md"}}
zh_common = {t for t in zh_targets if not t.lower().endswith(".png") and t not in {"README.md", "README-zh.md"}}
if en_common != zh_common:
    fail("README links: English and Chinese non-PNG local references differ")

for md_path, label, doc_index in docs:
    refs = links(md_path, doc_index)
    for line_number, ref in refs:
        resolved = (md_path.parent / ref).resolve()
        if not resolved.exists():
            fail(f"README links: document #{doc_index}:{line_number}: missing referenced path")
    print(f"{label}: {len(refs)} relative links resolve ({len(png_refs(md_path, doc_index))} PNG refs)")

install_re = re.compile(r"```sh\n\(.*?check_path_chain.*?\n\)\n```", re.S)
en_installs = install_re.findall(read_doc(en_md, 1))
zh_installs = install_re.findall(read_doc(zh_md, 2))
if len(en_installs) != 1 or len(zh_installs) != 1 or en_installs[0] != zh_installs[0]:
    fail("README links: install scripts missing or not byte-identical between languages")
print("install script: both READMEs contain the same byte-identical fail-closed install block")
PY
pass "README image references, relative links and bilingual reference consistency verified"

# 8. Live-service items are explicit manual SKIPs, never fake passes.
skip "local live inference: requires a running loopback Qwen4 server with loaded weights; only the offline fake-opener unit checks ran"
skip "cloud provider calls: require credentials kept outside the archive; no live request was made"
skip "Colab GPU smoke test and benchmark: require an authenticated account and compute units; no live run, throughput or price claim"
skip "Pi Agent end-to-end route: CLI version was observed read-only; provider credentials and model config stay external"

printf 'All L5 archive checks passed\n'

# L5 · Local & Cloud Compute Routing

[English](README.md) | [中文](README-zh.md)

[← Part 0 · The seven-layer map](../README.md)

L5 is the compute layer of the post-coding stack: **how a primary dev machine (M3 Max 64GB) and a 7×24 resident Linux machine split local resident inference, four layers of model and tool work, channel cooldown gating, layered worker/build concurrency and on-demand elastic build capacity**, and **which capabilities are reserved or accepted but not in production instead of daily practice**. The archive records the verified two-machine facts confirmed on 2026-12-24, keeps credential-free templates, and labels every boundary honestly. It contains no credentials, API keys, private repository names, internal hostnames or non-loopback IP addresses, personal paths, email addresses or task identifiers.

**Illustrated guide** · 01 Overview → 02 Routing → 03 Cooldown → 04 Builds & reserved

![Two-machine local and cloud compute routing: Splash 1.8.0 with Qwen4 and DFlash2 on loopback, reverse SSH reuse, Pi and DeepSeek, Codex and Agy review, reserved Colab](assets/01-cover-en.png)

## 1. What actually runs every day

After coding, compute is the scarce input. The practical answer here is not one omnipotent model; it is a small, verified set of two-machine habits with clear boundaries:

- **Local resident free inference is the high-frequency base.** The primary dev machine (M3 Max 64GB) runs **Splash 1.8.0** as a resident service loading the **original `mlx-community/Qwen4-35B-A3B-4bit`** plus the **`incoai/Qwen4-35B-A3B-DFlash2`** draft model. It listens on **loopback only**, supports **256K context** and **INT8 KV**, and unloads weights automatically after **2 minutes idle**. Almost all actual local Qwen4 load runs through **Pi Agent direct dispatch**, not through the optional `qwen4-batch` template. The 7×24 resident Linux machine reaches the same local service through a **reverse SSH tunnel**; for **private** tasks, failure and host-sleep actions are both **`stop`**, so private work never leaves the local route. For **public** high-frequency inspection, monitoring and light tasks, after **two failed rounds** the task switches to Pi + `opencode-go/deepseek-v4.1-flash` (high), and the public route also uses that cloud fallback when the primary dev machine sleeps. On 2026-12-24 it was confirmed that the original base model stays in use, rather than switching to community uncensored fine-tunes.
- **Four real model and tool layers divide daily work.** High-frequency inspection and light tasks run on Pi + local Qwen4; routine coding, tests, scripts, browser desktop work and scheduled automation run on Pi + `opencode-go/deepseek-v4.1-flash` (high); complex coding, architecture and interface design run on Codex + `gpt-6.3-astra` (high); frontend design, image generation, visual acceptance and independent review use strict cross-family GPT × Gemini review. Details and fallbacks are in section 3.
- **The cooldown breaker is live in production operation.** Before dispatching work, the routing layer reads each metered channel's state. A channel with no deterministic reset time gets `resume_at: null` to prevent automatic charges; a channel with an explicit reset time attempts recovery when due. `pi-openai` and `pi-google` are held with `resume_at: null`; `agy-claude` has an explicit reset time.
- **Concurrency and heavy builds are layered by task class.** One Bot may run at most **5 coding workers**; read-only, research and review work is not limited by that cap. On the 7×24 resident Linux machine, heavy builds and full tests (**Docker, PostgreSQL, Playwright**) run concurrently at most **2**. Overflow goes to an **on-demand ephemeral cloud build machine** (for example an `e2-standard-4` class shape) whose deployment acceptance is complete for heavy-build spillover; it is started only when needed, stopped and powered off after use, and is not an always-on compute cluster.
- **Reserved is not daily.** **Colab GPU/TPU is reserved and not in production** (subscription quota, official `google-colab-cli` 0.8.0 and a research guide exist, but there are zero active sessions, zero completed experiments and no daily calls). **`qwen4-batch` is accepted but not in production** (only one acceptance-test record per machine); it remains an optional loopback batch reference template, not a high-frequency daily workflow.
- **Generation is not review.** Frontend, image and visual acceptance work is reviewed across families: GPT (`gpt-6.3-astra`, xhigh) and Gemini (Agy `gemini-4-neon`, xhigh) review each other; if either is unavailable, Agy `claude-opus-5-5` (high) is the fallback.

## 2. Verified two-machine facts (2026-12-24)

These facts come from the two-machine verification with Atlas; only sanitized operational facts are reproduced:

| Area | Verified operating fact |
| --- | --- |
| Machines | **Primary dev machine (M3 Max 64GB)**, **7×24 resident Linux machine**, and an **on-demand ephemeral cloud build machine** started only for overflow |
| Local resident inference | Primary dev machine runs Splash 1.8.0 resident; loads original `mlx-community/Qwen4-35B-A3B-4bit` plus `incoai/Qwen4-35B-A3B-DFlash2` draft model; loopback only; 256K context; INT8 KV; weights unload automatically after 2 minutes idle; almost all actual local Qwen4 load uses Pi Agent direct dispatch, while `qwen4-batch` stays an optional reference template |
| 7×24 Linux reuse | The 7×24 resident Linux machine reuses the same local service through a reverse SSH tunnel; private routes stop rather than leave local, while public high-frequency routes fall back to cloud DeepSeek when the primary dev machine sleeps |
| Model decision (2026-12-24) | Stay on the original base model; do not switch to community uncensored fine-tunes |
| Routine automation | **17 enabled automations** were all switched to **Pi + DeepSeek** on 2026-12-21 |
| Worker concurrency cap | Per Bot: at most **5 coding workers**; read-only, research and review work is not limited by this cap |
| Heavy build cap | On the 7×24 resident Linux machine, heavy builds and full tests (Docker, PostgreSQL, Playwright) run concurrently at most **2** |
| Ephemeral build overflow | Deployment acceptance complete for an on-demand ephemeral cloud build machine (for example an `e2-standard-4` class shape); start only for overflow, stop and power off after use, not an always-on cluster |
| Colab GPU/TPU | **Reserved / not in production**: subscription quota held, official `google-colab-cli` 0.8.0 installed and research guide present; no active sessions, no completed experiments, no daily calls |
| `qwen4-batch` | **Accepted but not in production**: only one acceptance-test record per machine; kept as an optional loopback batch reference template, not part of the daily workflow |
| Measured boundary | Pi + lightweight models suit read-only review, inspection and short atomic tasks; complex multi-table and container integration tests measured noticeably slower than Codex, so those tasks route by observed performance |

No latency, throughput, token-rate, benchmark score or price is claimed in this archive. Performance routing uses the observed qualitative boundary above plus local capacity and security limits.

## 3. Real four-layer model and tool division

![Four-layer model and tool division: local Qwen4, Pi and DeepSeek, Codex and Agy, GPT and Gemini cross-family review, plus reserved items](assets/02-routing-en.png)

| Layer | Primary route | Alternatives and fallback | Operating rule |
| --- | --- | --- | --- |
| 1 · High-frequency inspection, monitoring and light tasks | **Pi + local Qwen4** (Splash 1.8.0 resident on loopback; Qwen4-35B base + DFlash2 draft) | **Private** tasks: `on_two_failures: stop` and `on_host_sleep: stop` (never leave local). **Public** high-frequency route (`cooldown_check: true`): after **two failed rounds** or when the primary dev machine sleeps, fall back to **Pi + `opencode-go/deepseek-v4.1-flash`** (high) | Almost all actual local Qwen4 load uses Pi Agent direct dispatch; the 7×24 Linux machine reaches the same service through a reverse SSH tunnel; do not confuse this with the optional `qwen4-batch` template |
| 2 · Routine coding, unit tests, scripts, browser/desktop operation, scheduled automation | **Pi + `opencode-go/deepseek-v4.1-flash`** (high) | Backup **Agy + Gemini Helium** (high); next backup **Pi + local Qwen4** (medium) | **17 enabled automations** all switched to Pi + DeepSeek on 2026-12-21 |
| 3 · Complex coding, architecture and interface design | **Codex + `gpt-6.3-astra`** (high; Fast/priority tier disabled) | Repeated dead-end troubleshooting escalates to **Agy + `gemini-4-neon`** (xhigh) | Heavy multi-table and container integration work (Docker, PostgreSQL, Playwright) belongs on Codex, not on lightweight Pi routes |
| 4 · Frontend design, image generation, visual acceptance and independent review | **Strict cross-family review**: GPT (`gpt-6.3-astra`, xhigh) and Gemini (Agy `gemini-4-neon`, xhigh) | If either family is unavailable, fall back to **Agy + `claude-opus-5-5`** (high) | Never let one family be the only reviewer; record the independent verdict |

**Measured boundary:** Pi + lightweight models are useful for read-only review, inspection and short atomic tasks. Complex multi-table and container integration tests measured clearly slower than Codex; route those heavy verification tasks to Codex and keep lightweight routes for what they do well.

## 4. Cooldown breaker: null resume stops auto-charge

![Cooldown state machine and sanitized channel semantics: available, cooling and exhausted; pi-openai and pi-google with null resume; agy-claude timed retry](assets/03-cooldown-en.png)

The cooldown file is a sanitized JSON map: each channel key points to a state object. The default for a channel without a deterministic reset time is `resume_at: null`, which stops automatic charge attempts; a channel with an explicit reset time may probe automatically when due. Raw failure logs, task identifiers and credentials are never stored.

### Production channel semantics

| Channel | Verified live semantics | Guard |
| --- | --- | --- |
| `local-qwen4` | Resident local loopback service; no metered API charge | Not skipped by cloud cooldown; local capacity and privacy boundary still apply |
| `pi-openai` (Pi OpenAI grant channel) | Grant exhausted; set `resume_at: null` | Prevents automatic top-up or charge; no automatic retry; fall back to local or alternate route |
| `pi-google` (AI Studio prepaid channel) | Grant exhausted and prepaid balance overdrawn, triggering **HTTP 402**; channel went offline, was removed from active routing rules, and only the cooldown key remains as a guard against accidental invocation | `resume_at: null`; never routed as an active channel |
| `agy-claude` | Explicit reset time exists; automatic recovery attempt at expiry | `resume_at` is the earliest probe lower bound; `check_at` must be greater than or equal to it |

### Normalized state schema

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `status` | string enum | yes | `available`, `cooling` or `exhausted` |
| `resume_at` | ISO-8601 string or `null` | yes (explicit key; value may be `null`) | Earliest probe lower bound; explicit `null` means no automatic resume and prevents auto-charge paths |
| `updated_at` | ISO-8601 string | yes | Last state transition time |
| `check_at` | ISO-8601 string | no | Optional scheduled check; when present it must be greater than or equal to `resume_at` |
| `reason` | short string | no | Sanitized code such as `grant_exhausted`, `prepaid_overdraft_http_402` or `rate_limit_backoff`; never raw logs |

State machine:

1. **`available`** — normal routing is allowed after budget and capacity checks.
2. **`cooling`** — an error set a timed backoff. `resume_at` is the lower bound for probing: requests skip the channel until `now >= resume_at` and, when `check_at` is present, until `now >= check_at`; then exactly one half-open probe is allowed. `check_at` must not be earlier than `resume_at`.
3. **`exhausted`** — quota or hard failure reached. Never blindly retry; when `resume_at` is `null`, no automatic retry or auto-charge is allowed. A later manual probe or a timestamped reset may return the channel to `available`.
4. **Fail closed on ambiguity.** If the state file is missing, unreadable, malformed or a timestamp cannot be parsed, treat the metered channel as unavailable and keep the local route. Logging is metadata only (timestamp, counts, elapsed seconds); no secrets.

The copyable example lives at [`examples/cooldown.example.json`](examples/cooldown.example.json). It uses the public channel semantics above plus a generic local resident entry; its timestamps are illustrative data, not a live log. The verifier parses it as strict single-document JSON, rejects duplicate keys and non-finite numbers, checks types, enums, timestamp formats and `check_at >= resume_at`, and checks the null-resume guards for `pi-openai` and `pi-google`.

## 5. Routing matrix, optional batch template and installation

[`examples/routing-matrix.example.yaml`](examples/routing-matrix.example.yaml) encodes the policy and **7 routes**: six active routes (`local-resident`, `public-high-frequency`, `routine-automation`, `complex-design`, `cross-family-review`, `heavy-build`) and one reserved route (`colab-reserved`, `reserved-not-in-production`). Every route has a unique `match.task_kind`, an explicit `model_shape`, and `on_two_failures` / `on_host_sleep` actions. The private `local-resident` route sets both actions and its fallback to `stop` with `cooldown_check: false`, so private work never leaves local; the separate public `public-high-frequency` route has `privacy: public`, `cooldown_check: true`, and uses `pi-deepseek` for two failed rounds or primary host sleep. The 13 policy keys record `fail_closed: true`, `max_cloud_retries: 0`, `coding_worker_max_per_bot: 5`, `read_only_research_review_unlimited: true`, `linux_heavy_build_concurrency_max: 2`, `require_cross_family_review: true`, `automations_switched_to_pi_deepseek: 17`, `high_frequency_fallback_when_primary_sleeps: deepseek-cloud`, `high_frequency_fallback_after_failed_rounds: 2`, `ephemeral_builder_shape: e2-standard-4`, `ephemeral_builder_status: deployment-accepted-stop-after-use`, `colab_status: reserved-not-in-production` and `qwen4_batch_status: accepted-not-in-production`. The `templates.qwen4-batch` entry records `accepted-not-in-production`, `one-acceptance-test-per-machine`, `optional-loopback-batch-reference` and `actual_local_load: pi-agent-direct-dispatch`.

**`qwen4-batch` is accepted but not in production.** It has only one acceptance-test record per machine and is retained as an optional loopback batch reference template, not as a daily high-frequency workflow. Actual local Qwen4 load runs almost entirely through Pi Agent direct dispatch. [`examples/qwen4-batch.example.py`](examples/qwen4-batch.example.py) is the sanitized, copyable template:

- accepts JSONL lines with string `id` and `text`, or explicit UTF-8 files;
- validates the endpoint as loopback only, rejects URL userinfo, any query string and fragments, bypasses proxies and refuses redirects;
- sends an OpenAI-compatible chat completion request to `http://127.0.0.1:<port>/v1/chat/completions` with `response_format: {"type": "json_object"}` and `temperature: 0`;
- uses `ThreadPoolExecutor` with concurrency strictly within `1`–`5`;
- asks for `reasoning_effort: "none"` first, retries once at `"low"` only for content failures (`invalid_json`, `expected_object`, `missing_required_keys`), and never retries HTTP or transport errors;
- rejects `NaN`/`Infinity`, requires a JSON object and checks the required key subset;
- rejects duplicate JSON keys in the outer and nested response envelope;
- prints a metadata-only summary to stderr (UTC timestamp, total, ok, retried_low, failed, elapsed seconds) and writes per-row JSONL results.

See [`examples/README.md`](examples/README.md) for field notes and optional usage instructions.

### Install the templates (fail-closed, no overwrite)

Run from the `L5-compute-routing/` directory with any POSIX `sh` (no Bash-only arrays). The single preflight rejects raw newlines in `HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `PWD` and source-path variables before any other command substitution or write; it checks all three source files, including every path component of each source path for symlinks, and every destination, parent and child path before writing anything. Source files must be readable, directory paths must not contain symlinks and must be searchable and writable, and existing targets or symlinks are refused. Files are created exclusively with `umask 077`; any write or chmod failure rolls back every file created in the attempt, then removes every newly created empty directory in reverse creation order and returns non-zero. It never overwrites an existing configuration.

```sh
(
  set -eu
  umask 077
  NL=$(printf '
X')
  NL=${NL%X}

  refuse() {
    printf '%s
' "$1" >&2
    exit 1
  }

  refuse_newline() {
    check_label="$1"
    check_value="$2"
    case "$check_value" in
      *"$NL"*) refuse "Refusing to install: $check_label must not contain a newline" ;;
    esac
  }

  raw_home="${HOME-}"
  raw_xdg_config="${XDG_CONFIG_HOME-}"
  raw_xdg_data="${XDG_DATA_HOME-}"
  raw_pwd="${PWD-}"
  source_cooldown="examples/cooldown.example.json"
  source_matrix="examples/routing-matrix.example.yaml"
  source_batch="examples/qwen4-batch.example.py"

  refuse_newline "HOME" "$raw_home"
  refuse_newline "XDG_CONFIG_HOME" "$raw_xdg_config"
  refuse_newline "XDG_DATA_HOME" "$raw_xdg_data"
  refuse_newline "PWD" "$raw_pwd"
  refuse_newline "source path" "$source_cooldown"
  refuse_newline "source path" "$source_matrix"
  refuse_newline "source path" "$source_batch"
  if [ -z "$raw_pwd" ]; then
    refuse "Refusing to install: PWD is not set; merge manually."
  fi

  normalize_path() {
    normalize_target="$1"
    if [ -d /private/tmp ] && [ -e /private/var ]; then
      case "$normalize_target" in
        /tmp) normalize_target="/private/tmp" ;;
        /tmp/*) normalize_target="/private/tmp/${normalize_target#/tmp/}" ;;
        /var) normalize_target="/private/var" ;;
        /var/*) normalize_target="/private/var/${normalize_target#/var/}" ;;
      esac
      case "$normalize_target" in
        /etc) normalize_target="/private/etc" ;;
        /etc/*) normalize_target="/private/etc/${normalize_target#/etc/}" ;;
      esac
    fi
    printf '%s
' "$normalize_target"
  }

  trim_trailing_slashes() {
    trim_target="$1"
    while [ "$trim_target" != "/" ] && [ "${trim_target%/}" != "$trim_target" ]; do
      trim_target="${trim_target%/}"
    done
    printf '%s
' "$trim_target"
  }

  check_path_chain() {
    refuse_newline "path" "$1"
    check_path=$(normalize_path "$1")
    case "$check_path" in
      /*) ;;
      *) refuse "Refusing to install: path must be absolute: $check_path" ;;
    esac
    case "/$check_path/" in
      *"/../"*|*"/./"*) refuse "Refusing to install: path must be normalized: $check_path" ;;
    esac
    while [ "$check_path" != "/" ]; do
      if [ -L "$check_path" ]; then
        refuse "Refusing to install: symlink in path $check_path; merge manually."
      fi
      check_path=$(dirname "$check_path")
    done
  }

  check_dir_target() {
    target_dir="$1"
    check_path_chain "$target_dir"
    if [ -e "$target_dir" ]; then
      if [ ! -d "$target_dir" ] || [ ! -x "$target_dir" ] || [ ! -w "$target_dir" ]; then
        refuse "Refusing to install: $target_dir must be a writable, searchable real directory; merge manually."
      fi
      return 0
    fi
    probe="$target_dir"
    while [ ! -e "$probe" ] && [ ! -L "$probe" ]; do
      next_probe=$(dirname "$probe")
      if [ "$next_probe" = "$probe" ]; then
        break
      fi
      probe="$next_probe"
    done
    if [ -L "$probe" ] || [ ! -d "$probe" ] || [ ! -x "$probe" ] || [ ! -w "$probe" ]; then
      refuse "Refusing to install: no writable, searchable parent for $target_dir; merge manually."
    fi
  }

  check_file_target() {
    target_file="$1"
    check_path_chain "$target_file"
    if [ -e "$target_file" ] || [ -L "$target_file" ]; then
      refuse "Refusing to install: $target_file already exists or is a symlink; merge manually."
    fi
  }

  check_source_file() {
    source_checked="$1"
    refuse_newline "source path" "$source_checked"
    if [ -L "$source_checked" ] || [ ! -f "$source_checked" ] || [ ! -r "$source_checked" ]; then
      refuse "Refusing to install: source file missing or unreadable: $source_checked"
    fi
    case "$source_checked" in
      /*) source_abs="$source_checked" ;;
      *) source_abs="$raw_pwd/$source_checked" ;;
    esac
    check_path_chain "$source_abs"
  }

  config_env="${raw_xdg_config:-$raw_home/.config}"
  data_env="${raw_xdg_data:-$raw_home/.local/share}"
  config_base=$(normalize_path "$(trim_trailing_slashes "$config_env")")
  data_base=$(normalize_path "$(trim_trailing_slashes "$data_env")")
  config_dir="$config_base/l5-compute-routing"
  data_dir="$data_base/l5-compute-routing"
  cooldown_dst="$config_dir/cooldown.json"
  matrix_dst="$config_dir/routing-matrix.yaml"
  batch_dst="$data_dir/qwen4-batch.py"

  for source_file in "$source_cooldown" "$source_matrix" "$source_batch"; do
    refuse_newline "source path" "$source_file"
    check_source_file "$source_file"
  done

  # Preflight every directory, symlink component and target before any write.
  check_dir_target "$config_dir"
  check_dir_target "$data_dir"
  for target in "$cooldown_dst" "$matrix_dst" "$batch_dst"; do
    check_file_target "$target"
  done

  created_files=""
  created_dirs=""
  cleanup() {
    cleanup_status=$?
    trap - 0
    if [ "$cleanup_status" -ne 0 ]; then
      if [ -n "$created_files" ]; then
        printf '%s
' "$created_files" | while IFS= read -r created_file; do
          if [ -n "$created_file" ]; then
            rm -f "$created_file" 2>/dev/null || true
          fi
        done
      fi
      if [ -n "$created_dirs" ]; then
        printf '%s
' "$created_dirs" | while IFS= read -r created_dir; do
          if [ -n "$created_dir" ]; then
            rmdir "$created_dir" 2>/dev/null || true
          fi
        done
      fi
    fi
    exit "$cleanup_status"
  }
  trap cleanup 0

  ensure_dir() {
    ensure_target="$1"
    refuse_newline "directory path" "$ensure_target"
    case "$ensure_target" in
      /*) ensure_rest="${ensure_target#/}" ;;
      *) refuse "Refusing to install: directory path must be absolute: $ensure_target" ;;
    esac
    ensure_build=""
    while [ -n "$ensure_rest" ]; do
      ensure_component="${ensure_rest%%/*}"
      if [ "$ensure_component" = "$ensure_rest" ]; then
        ensure_rest=""
      else
        ensure_rest="${ensure_rest#*/}"
      fi
      if [ -z "$ensure_component" ]; then
        continue
      fi
      ensure_build="$ensure_build/$ensure_component"
      if [ -L "$ensure_build" ]; then
        refuse "Refusing to install: symlink in path $ensure_build; merge manually."
      fi
      if [ -e "$ensure_build" ]; then
        if [ ! -d "$ensure_build" ] || [ ! -x "$ensure_build" ]; then
          refuse "Refusing to install: $ensure_build must be a searchable real directory; merge manually."
        fi
      else
        if ! mkdir "$ensure_build" 2>/dev/null; then
          refuse "Refusing to install: could not create directory $ensure_build; rolled back."
        fi
        created_dirs=$(printf '%s
%s' "$ensure_build" "$created_dirs")
      fi
    done
  }

  write_new() {
    write_source="$1"
    write_dest="$2"
    refuse_newline "source path" "$write_source"
    refuse_newline "destination path" "$write_dest"
    if [ -e "$write_dest" ] || [ -L "$write_dest" ]; then
      refuse "Refusing to install: $write_dest already exists or is a symlink; merge manually."
    fi
    if ! ( set -C; : > "$write_dest" ); then
      refuse "Refusing to install: could not exclusively create $write_dest; merge manually."
    fi
    created_files=$(printf '%s
%s' "$created_files" "$write_dest")
    if ! cat "$write_source" > "$write_dest"; then
      refuse "Refusing to install: could not write $write_dest; rolled back."
    fi
  }

  ensure_dir "$config_dir"
  ensure_dir "$data_dir"

  write_new "$source_cooldown" "$cooldown_dst"
  write_new "$source_matrix" "$matrix_dst"
  write_new "$source_batch" "$batch_dst"
  if ! chmod 700 "$batch_dst"; then
    refuse "Refusing to install: could not set executable permissions on $batch_dst; rolled back."
  fi
)
```

### Optional template usage

```sh
# Show the optional batch template CLI options
python3 examples/qwen4-batch.example.py --help

# Offline syntax and CLI check of the template; no model call is made
python3 -B examples/qwen4-batch.example.py --help

# Optional loopback batch run only when the local endpoint is up
printf '%s\n' '{"id":"doc-1","text":"Short source text"}' \
  | python3 examples/qwen4-batch.example.py \
      --input - --prompt 'Extract the main topic as JSON.' \
      --schema topic --concurrency 5
```

Do not point `--endpoint` at a remote host; the template rejects non-loopback endpoints by design. `qwen4-batch` is an optional reference, not the resident Splash service and not a daily workflow. Keep provider credentials in the client's own credential store, never in this archive, in `cooldown.json`, in the routing matrix or in a cloud notebook.

## 6. Heavy builds, elastic overflow and reserved items

![Build concurrency cap 2 on the resident Linux machine, on-demand ephemeral cloud builder, accepted-not-production batch template and reserved Colab GPU/TPU](assets/04-workflow-en.png)

| Item | Status | Operating rule |
| --- | --- | --- |
| Worker pool | Daily, active | Per Bot: at most **5 coding workers**; read-only, research and review work is unlimited by this cap |
| Resident Linux heavy builds | Daily, active | Heavy builds and full tests (Docker, PostgreSQL, Playwright) run concurrently at most **2** on the 7×24 resident Linux machine |
| Ephemeral cloud build overflow | On-demand only, deployment accepted | For example an `e2-standard-4` class machine started only when work exceeds the resident cap; stop and power off after use; not an always-on cluster |
| `qwen4-batch` loopback batch template | Accepted, not in production | One acceptance-test record per machine; optional reference template, not daily routing |
| Colab GPU/TPU | **Reserved, not in production** | Subscription quota, official `google-colab-cli` 0.8.0 and a research guide exist; **zero active sessions, zero completed experiments, no daily calls** |

The operating loop:

1. **Read the channel state first.** For any metered route, follow the cooldown rule: `resume_at: null` means no automatic retry; a timestamp allows a scheduled probe when due. `pi-google` went offline after its grant exhausted and prepaid balance overdrew with HTTP 402; it stays removed from active rules, keeping only the cooldown key as a guard against accidental invocation.
2. **Route by measured boundaries and privacy.** High-frequency inspection for **private** tasks stays on local Pi + Qwen4 and sets failure or host-sleep to `stop` (never leaves local); for **public** high-frequency tasks, after two failed rounds or primary host sleep it switches to Pi + `opencode-go/deepseek-v4.1-flash` (high) with cooldown gating. Routine automation also goes to Pi + `opencode-go/deepseek-v4.1-flash` (17 automations switched on 2026-12-21); complex coding and architecture go to Codex + `gpt-6.3-astra`; cross-family visual and independent review uses GPT × Gemini with `claude-opus-5-5` fallback.
3. **Watch local capacity.** Local resident inference is loopback-only with 256K context, INT8 KV and 2-minute idle weight unload; the 7×24 Linux machine reuses it via reverse SSH tunnel and falls back to cloud DeepSeek for public high-frequency tasks when the primary dev machine sleeps.
4. **Respect layered concurrency and spill over ephemerally.** One Bot runs at most 5 coding workers; read-only, research and review work is not capped by that number. Keep resident Linux heavy-build concurrency at 2; start the `e2-standard-4` class ephemeral cloud build machine only for overflow, then stop and power it off.
5. **Verify deterministically and keep review independent.** Run tests, required-field checks, `git diff --check`, `git show --check` and [`verify.sh`](verify.sh); cross-family review is separate from generation.
6. **Do not promote reserved work by wording.** Colab GPU/TPU has no active sessions or completed experiments in this operating setup; `google-colab-cli` capability references (GPU `T4`, `L4`, `G4`, `H100`, `A100`; TPU `v5e1`, `v6e1`) are documented for a future approved evaluation only, and no GPU throughput or price is claimed.

## 7. Verification

[`verify.sh`](verify.sh) prints English `PASS` / `SKIP` / `FAIL` lines. The privacy scan runs first and checks both text contents and relative filenames; violations report only redacted file indexes, line numbers and categories, never matched text, injected terms or filenames. Python checks use explicit checks instead of `assert`, so they stay strict under `PYTHONOPTIMIZE=1`.

```bash
cd L5-compute-routing
./verify.sh

# Repeat with optimised Python (no assert statements can be stripped)
PYTHONOPTIMIZE=1 ./verify.sh

# Optional external privacy denylist (never stored in the repository)
L5_PRIVACY_DENYLIST="private-term" ./verify.sh
L5_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh

# Generic aliases are also accepted
DENYLIST="private-term" ./verify.sh
```

The script requires `bash`, `python3` and `ruby` (for real YAML parsing and typed validation). Offline checks:

- Privacy scan first: absolute user paths, home-relative private paths, private key blocks, token-like secrets, credential assignments, bearer tokens, email addresses, non-loopback IPv4 addresses and compressed or full IPv6 addresses, sensitive JSON keys with non-empty values, duplicate JSON keys, non-finite JSON constants and external denylist terms. External denylist files that are symlinks are refused; archive symlink entries, including dangling links, are rejected by inventory without echoing filenames. Loopback literals such as `127.0.0.1`, `::1` and `localhost` are allowed because the local endpoint contract requires them; other IP addresses are rejected.
- Exact inventory: 16 files (3 root documents/scripts, 4 example files, 9 asset files including `assets/README.md`).
- Strict JSON parse and typed cooldown validation: duplicate keys and `NaN`/`Infinity` are rejected; 4 example channel entries (`local-qwen4`, `pi-openai`, `pi-google`, `agy-claude`), allowed status enum with a string type check before membership (arrays or other types fail cleanly), ISO-8601 timestamps or `null`, required `status`, `updated_at` and an **explicit `resume_at` key on every entry** (value may be explicit `null`, key omission fails), `check_at >= resume_at`, nanosecond-precision timestamp tuples, and null-resume guards for `pi-openai` and `pi-google` with an explicit timed resume for `agy-claude`.
- Strict single-document YAML parse and typed routing-matrix validation: extra YAML documents and duplicate keys are rejected; `version` and policy counts must be integers; 13 policy keys (including per-Bot coding-worker cap 5, Linux heavy-build concurrency cap 2, two-round local fallback, `e2-standard-4` ephemeral builder shape), 7 routes (6 active plus `colab-reserved` marked `reserved-not-in-production`), unique `match.task_kind` values, locked `model_shape` values (rejecting inactive `pi-google` or `colab-production` shapes in active routes), explicit `on_two_failures`/`on_host_sleep` actions and the `templates.qwen4-batch` status `accepted-not-in-production` with `actual_local_load: pi-agent-direct-dispatch` are checked; private routes must target `local-qwen4`, keep `cooldown_check: false` and set all failure/sleep/fallback actions to `stop`, while `public-high-frequency` must be public with `cooldown_check: true` and cloud DeepSeek actions.
- Python compile and offline unit checks for the optional batch template: compilation and AST inspection treat warnings as errors and reject sensitive variable, key, keyword and function parameter default assignments without echoing source, values or paths; the loopback guard accepts loopback and rejects non-loopback hosts, query strings and fragments; strict JSON rejects `NaN`, duplicate keys and missing required keys, including duplicate keys in the outer or nested response envelope; content-failure retry moves from `none` to `low`, and transport failures do not retry. `bash -n` checks `verify.sh`.
- English-only text for code, configs, scripts, `README.md`, `assets/README.md` and `examples/README.md`; only `README-zh.md` may contain Chinese.
- PNG assets: exactly 8 files, each `1080 × 1440`, valid chunk CRCs, no `tEXt`/`iTXt`/`zTXt` metadata, and strict `IEND` termination with zero bytes after it.
- Markdown links and README references: every relative link in `README.md`, `README-zh.md`, `assets/README.md` and `examples/README.md` must resolve; `README.md` references the 4 English PNGs, `README-zh.md` references the 4 Chinese PNGs, `assets/README.md` references all 8, the two languages reference the same non-PNG example files, and both READMEs must contain byte-identical fail-closed POSIX install scripts.

Manual `SKIP` items (not counted as passes):

- **Local live resident inference:** Splash 1.8.0 with Qwen4-35B and DFlash2 on loopback is a real resident service (almost all actual local load goes through Pi Agent direct dispatch), but this archive does not call it; the optional batch template is tested offline with a fake opener only.
- **Cloud provider calls:** require credentials outside the repository; the archive contains no keys and does not call any provider.
- **Colab GPU/TPU live run and benchmark:** reserved/not in production with no active sessions, no completed experiments and no daily calls; no account data, live latency, throughput or price is claimed.
- **Pi, Codex, Agy and qwen4-batch end-to-end routing:** model/provider configuration and credentials stay outside this archive; the optional `qwen4-batch` template is accepted but not in production, with only one acceptance-test record per machine.

## 8. Privacy, attribution and scope

This archive contains no credentials, API keys, tokens, private keys, absolute user paths, private repository names, internal hostnames, non-loopback IP addresses, personal email addresses or task identifiers. Machines are described only as **primary dev machine (M3 Max 64GB)**, **7×24 resident Linux machine** and **on-demand ephemeral cloud build machine**. The eight PNGs carry no text metadata chunks. Sanitization compared with the live setup:

- **Local resident inference:** records only the public model ids, loopback protocol, 256K context, INT8 KV, 2-minute idle unload and reverse SSH reuse pattern; no hostnames, IP addresses, keys or personal paths.
- **Cooldown state:** uses public channel semantics (`pi-openai`, `pi-google`, `agy-claude`) plus a generic `local-qwen4` entry; raw failure logs, task identifiers and credentials are omitted.
- **Cloud and model configuration:** no provider endpoints, account ids, billing details, API keys or tokens are included. Model names, effort levels, the sanitized `HTTP 402` channel event, worker caps and the generic `e2-standard-4` ephemeral shape describe the verified routing facts only.
- **Colab:** only the reserved status and the installed public CLI version (0.8.0) plus guide reference are recorded; no account email, session id, OAuth config, quota balance or notebook output is archived.
- **`qwen4-batch`:** header and docs mark it accepted but not in production; only sanitized template logic is included.
- **Illustrations:** all eight PNGs are generated locally from neutral vector drawings with no account names, private paths, hostnames, keys, device identifiers, external links or QR codes.

### Upstream attribution

- **Splash 1.8.0, Qwen4, MLX and DFlash2:** Splash is the resident model server observed on the primary dev machine; `mlx-community/Qwen4-35B-A3B-4bit` and `incoai/Qwen4-35B-A3B-DFlash2` are referenced by public model id only. This archive is not affiliated with or endorsed by these projects.
- **Pi, Agy and Codex:** named as local agent/tool surfaces for the verified routing layers; their configuration, credentials and provider accounts remain outside this archive.
- **DeepSeek, GPT, Gemini and Claude:** model/provider names are referenced by their public route names only; no account data or keys are included.
- **Google Colab CLI:** referenced by installed public version 0.8.0 and documented accelerator categories; reserved/not in production here, with no Colab account data included.
- **Other tools named in the documentation:** Python, JSON, YAML, MLX, OpenAI-compatible chat completions, Git and Markdown are referenced by name only. Nothing in this archive is affiliated with or endorsed by those projects.

## File layout

```text
L5-compute-routing/
├── README.md                          # English overview
├── README-zh.md                       # Chinese overview
├── verify.sh                          # Privacy-first verification script
├── assets/
│   ├── README.md                      # all eight illustrations
│   ├── 01-cover.png                   # cover (Chinese)
│   ├── 01-cover-en.png                # cover (English)
│   ├── 02-routing.png                 # four-layer division (Chinese)
│   ├── 02-routing-en.png              # four-layer division (English)
│   ├── 03-cooldown.png                # cooldown breaker (Chinese)
│   ├── 03-cooldown-en.png             # cooldown breaker (English)
│   ├── 04-workflow.png                # builds, boundaries and reserved items (Chinese)
│   └── 04-workflow-en.png             # builds, boundaries and reserved items (English)
└── examples/
    ├── README.md                      # example and field notes
    ├── cooldown.example.json          # sanitized cooldown state example
    ├── routing-matrix.example.yaml    # 6-route policy with reserved status
    └── qwen4-batch.example.py         # optional loopback batch template (accepted, not in production)
```

[MIT license](../LICENSE)

# L5 examples

Three credential-free templates support the [English guide](../README.md) and [Chinese guide](../README-zh.md). They are sanitized examples, not live configuration: no credentials, provider accounts, task ids, host identifiers or personal paths are stored here.

| File | Purpose | Offline check |
| --- | --- | --- |
| [`cooldown.example.json`](cooldown.example.json) | Sanitized cooldown state example using public channel semantics plus a generic local resident entry | Parsed and type-checked strictly by `verify.sh` |
| [`routing-matrix.example.yaml`](routing-matrix.example.yaml) | Seven-route policy (six active, one reserved), layered worker/build concurrency caps, private stop semantics and the accepted-not-in-production `qwen4-batch` template entry | Parsed with a real YAML parser and type-checked by `verify.sh` |
| [`qwen4-batch.example.py`](qwen4-batch.example.py) | Optional loopback strict-JSON batch template, accepted but not in production (one acceptance-test record per machine) | Compiled and unit-tested offline by `verify.sh` with a fake opener |

## Cooldown state

`cooldown.example.json` is a top-level map of channel id to state object. Allowed normalized states are `available`, `cooling` and `exhausted`. The example covers all three states and records the verified production semantics without raw logs, task ids or credentials:

- `local-qwen4`: `available`; resident loopback service, no metered API charge.
- `pi-openai` (Pi OpenAI grant channel): `exhausted` with `resume_at: null`; grant exhausted, null resume prevents automatic top-up or charge.
- `pi-google` (AI Studio prepaid channel): `exhausted` with `resume_at: null`; grant exhausted and prepaid balance overdrawn, triggering HTTP 402, then offline; removed from active routing rules, keeping only the cooldown key as a guard against accidental invocation.
- `agy-claude`: `cooling` with an explicit `resume_at` and a `check_at` greater than or equal to it; at expiry an automatic recovery attempt is allowed.

Required fields:

- `status`: one of `available`, `cooling`, `exhausted`.
- `updated_at`: ISO-8601 UTC timestamp string.
- `resume_at`: ISO-8601 UTC timestamp string or explicit `null`; the key must be present on every entry (omitting the key fails), `null` means no automatic resume and blocks auto-charge paths.

Optional fields:

- `check_at`: ISO-8601 UTC timestamp string; when present, `resume_at` must also be present and `check_at` must be greater than or equal to `resume_at`.
- `reason`: short sanitized code such as `grant_exhausted`, `prepaid_overdraft_http_402` or `rate_limit_backoff`.

Do not put API keys, tokens, raw error dumps or task identifiers in this file.

## Routing matrix

`routing-matrix.example.yaml` declares `version: 1`, 13 `policy` keys, seven `routes` and one `templates.qwen4-batch` entry. Each route carries a distinct `match.task_kind`, a locked `model_shape`, and explicit `on_two_failures` / `on_host_sleep` actions.

Policy keys record `fail_closed: true`, `max_cloud_retries: 0`, `coding_worker_max_per_bot: 5`, `read_only_research_review_unlimited: true`, `linux_heavy_build_concurrency_max: 2`, `require_cross_family_review: true`, `automations_switched_to_pi_deepseek: 17`, `high_frequency_fallback_when_primary_sleeps: deepseek-cloud`, `high_frequency_fallback_after_failed_rounds: 2`, `ephemeral_builder_shape: e2-standard-4`, `ephemeral_builder_status: deployment-accepted-stop-after-use`, `colab_status: reserved-not-in-production` and `qwen4_batch_status: accepted-not-in-production`.

Active routes:

- `local-resident` -> `local-qwen4`, `privacy: private`, Splash 1.8.0 + Qwen4-35B + DFlash2 on loopback, no cloud cooldown check, `on_two_failures: stop`, `on_host_sleep: stop`, fallback `stop` (private tasks never leave local).
- `public-high-frequency` -> `pi-deepseek`, `privacy: public`, `cooldown_check: true`, Pi + `opencode-go/deepseek-v4.1-flash` (high), tests-and-diff review; two failed rounds or primary host sleep fall back to cloud `pi-deepseek`.
- `routine-automation` -> `pi-deepseek`, Pi + `opencode-go/deepseek-v4.1-flash` (high), tests-and-diff review, Agy + Gemini Helium high fallback.
- `complex-design` -> `codex-astra`, Codex + `gpt-6.3-astra` (high, Fast/priority disabled), cross-family GPT × Gemini review, Agy `gemini-4-neon` xhigh fallback.
- `cross-family-review` -> `cross-family-gpt-gemini`, strict GPT xhigh and Gemini xhigh independent review, Agy `claude-opus-5-5` high fallback.
- `heavy-build` -> `linux-resident-build`, resident Linux heavy-build/full-test concurrency cap 2 (Docker, PostgreSQL, Playwright) plus an on-demand `e2-standard-4` class ephemeral cloud builder stopped after use.

Reserved route:

- `colab-reserved` has status `reserved-not-in-production`, target `colab-gpu-tpu`, model shape `google-colab-cli-0.8.0-no-active-sessions`, and `stop` fallback. It reflects only a subscription quota, installed CLI 0.8.0 and research guide, with zero active sessions, zero completed experiments and no daily calls.

Template entry:

- `templates.qwen4-batch` records status `accepted-not-in-production`, evidence `one-acceptance-test-per-machine`, role `optional-loopback-batch-reference` and actual local load `pi-agent-direct-dispatch`.

## Optional loopback batch template

`qwen4-batch.example.py` is **accepted but not in production** (only one acceptance-test record per machine) and is an optional reference template, not the resident Splash service and not a daily workflow. Almost all actual local Qwen4 load runs through Pi Agent direct dispatch. It needs Python 3 and the standard library only. It defaults to `http://127.0.0.1:8002/v1/chat/completions`, model `mlx-community/Qwen4-35B-A3B-4bit`, concurrency `5`, timeout `45` seconds and required keys passed with `--schema`.

Useful commands:

```sh
python3 qwen4-batch.example.py --help
python3 -B qwen4-batch.example.py --help
printf '%s\n' '{"id":"doc-1","text":"Short source text"}' \
  | python3 qwen4-batch.example.py \
      --input - --prompt 'Extract the main topic as JSON.' --schema topic
```

The template rejects non-loopback endpoints, proxies, redirects, URL userinfo, query strings, fragments, `NaN`/`Infinity`, duplicate JSON keys (including duplicate keys in the outer or nested response envelope), non-object JSON and missing required keys. It only checks the required-key subset and object type rather than a full JSON Schema. It retries once at `reasoning_effort: "low"` only when the model returns invalid or incomplete JSON; HTTP status and transport errors are returned without retry. A metadata-only summary line goes to stderr. Live inference requires the local loopback endpoint and is a manual `SKIP` during archive verification; the template remains an optional reference, not a production daily workflow.

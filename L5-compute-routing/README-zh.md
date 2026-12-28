# L5 · 本地与云端算力路由

[English](README.md) | [中文](README-zh.md)

[← Part 0 · 七层全景图](../README.md)

L5 是后写代码工具栈里的算力层：**主力开发机（M3 Max 64GB）与 7×24 常驻 Linux 机如何分担本地常驻推理、四层模型与工具分工、通道冷却熔断、分层并发上限，以及按需弹性构建能力**，并明确 **哪些能力只是已预留或已验收未投产，而不是日常实践**。本归档记录 2026-12-24 双机核实的运行事实，保留无凭据模板，并诚实标注每一条边界。仓库不包含任何凭据、API Key、私仓名、内部主机名或非回环 IP、个人路径、邮箱或任务号。

**配图顺序** · 01 总览 → 02 分工 → 03 冷却 → 04 构建与预留

![双机本地与云端算力路由：回环上的 Splash 1.8.0 + Qwen4 + DFlash2、反向 SSH 复用、Pi 与 DeepSeek、Codex 与 Agy 复审、预留 Colab](assets/01-cover.png)

## 1. 每天真正在跑什么

当 Agent 产出大部分代码后，算力成为稀缺输入。这里的答案不是单一万能模型，而是一组经过核实、边界清晰的双机习惯：

- **本地免费常驻推理是高频底座。** 主力开发机（M3 Max 64GB）常驻运行 **Splash 1.8.0**，加载**原版 `mlx-community/Qwen4-35B-A3B-4bit`** 与 **`incoai/Qwen4-35B-A3B-DFlash2`** 草稿模型；**仅监听本机回环**，支持 **256K 上下文**、**INT8 KV**，并在**空闲 2 分钟自动卸载权重**。实际本地 Qwen4 负载几乎全部走 **Pi Agent 直接派活**，而不是可选 `qwen4-batch` 模板。7×24 常驻 Linux 机通过**反向 SSH 隧道**复用同一本地服务。**私密任务**的失败与主机休眠动作均设为 **`stop`**，绝不出云、留在本地等待；**非私密**高频巡检、监听与轻活在两轮失败后切到 Pi + `opencode-go/deepseek-v4.1-flash`（high），该公开路由在主力开发机休眠时段也回退云端。2026-12-24 已确认继续使用原版，不切换到社区去审查微调版。
- **真实的四层模型与工具分工。** 高频巡检与轻活走 Pi + 本地 Qwen4；常规编码、单测、脚本、浏览器桌面操作与定时自动化走 Pi + `opencode-go/deepseek-v4.1-flash`（high）；复杂编码、架构与接口设计走 Codex + `gpt-6.3-astra`（high）；前端设计、图片生成、视觉验收与独立复审走 GPT × Gemini 严格异家族互审。细节与回退见第 3 节。
- **冷却熔断开关在真实运行中。** 派工前只读检查通道状态：没有确定续费/重置时间的通道设 `resume_at: null` 防止自动扣费；有明确重置时间的通道到期自动尝试恢复。`pi-openai` 与 `pi-google` 以 `resume_at: null` 留作护栏；`agy-claude` 有明确重置时间。
- **按任务类型分层限制并发与重型构建。** 单 Bot 最多运行 **5 个编码 Worker**；只读、调研与审查不受该上限限制。7×24 常驻 Linux 机上的重型构建与全量测试（**Docker、PostgreSQL、Playwright**）同时不超过 **2 个**。超出部分走**按需临时云端构建机**（例如 `e2-standard-4` 规格备选机），已完成部署验收用于重型构建分流；仅需要时启动，用完即停、平时关机，不是常驻算力集群。
- **预留不等于日常。** **Colab GPU/TPU 仅为预留、未投产**：虽持有订阅额度、已安装官方 `google-colab-cli` 0.8.0 并留有调研指南，但无活跃会话、无已完成实验、无日常调用。**`qwen4-batch` 已验收但未投产**：仅各机 1 条验收测试记录，保留为可选的回环批量参考模板，不是高频日常工作流。
- **生成 ≠ 审查。** 前端、图片与视觉验收严格跨家族：GPT（`gpt-6.3-astra` xhigh）与 Gemini（Agy `gemini-4-neon` xhigh）互相复审；任一家不可用时以 Agy `claude-opus-5-5`（high）兜底。

## 2. 双机实查事实（2026-12-24）

以下事实来自与 Atlas 的双机核实，仅复述已脱敏的运行事实：

| 项目 | 经核实的运行事实 |
| --- | --- |
| 机器 | **主力开发机（M3 Max 64GB）**、**7×24 常驻 Linux 机**，以及仅在溢出时按需启动的**临时云端构建机** |
| 本地常驻推理 | 主力开发机常驻 Splash 1.8.0，加载原版 `mlx-community/Qwen4-35B-A3B-4bit` 与 `incoai/Qwen4-35B-A3B-DFlash2` 草稿模型；仅回环监听；256K 上下文；INT8 KV；空闲 2 分钟自动卸载权重；实际本地 Qwen4 负载几乎全走 Pi Agent 直接派活，`qwen4-batch` 仅为可选参考模板 |
| 7×24 Linux 复用 | 7×24 常驻 Linux 机通过反向 SSH 隧道复用同一本地服务；私密路由以 `stop` 留在本地，非私密高频路由在主力开发机休眠时段回退云端 DeepSeek |
| 模型决策（2026-12-24） | 继续使用原版；不切换到社区去审查微调版 |
| 常规自动化 | **17 条启用自动化**已于 2026-12-21 全部切换到 **Pi + DeepSeek** |
| Worker 并发上限 | 单 Bot 编码 Worker 最多 **5 个**；只读、调研与审查不受该上限限制 |
| 重型构建上限 | 7×24 常驻 Linux 机上的重型构建与全量测试（Docker、PostgreSQL、Playwright）同时不超过 **2 个** |
| 临时构建机溢出 | 按需临时云端构建机（例如 `e2-standard-4` 规格备选机）已完成部署验收用于重型构建分流；仅溢出时启动，用完即停、平时关机，不是常驻算力集群 |
| Colab GPU/TPU | **仅预留 / 未投产**：持有订阅额度、已安装官方 `google-colab-cli` 0.8.0 与调研指南；无活跃会话、无已完成实验、无日常调用 |
| `qwen4-batch` | **已验收 / 未投产**：仅各机 1 条验收测试记录；保留为可选回环批量参考模板，不在日常工作流中 |
| 实测边界 | Pi + 轻量模型适合只读审查、巡检与短程原子活；复杂多表与容器集成测试实测明显慢于 Codex，按实测结果分流 |

本归档不声称任何延迟、吞吐、token 速率、基准分数或价格。性能分流只依据上述实测的定性边界以及本机容量与安全限制。

## 3. 真实四层模型与工具分工

![四层模型与工具分工：本地 Qwen4、Pi 与 DeepSeek、Codex 与 Agy、GPT 与 Gemini 跨家族复审，以及预留项](assets/02-routing.png)

| 层级 | 主路由 | 备选与回退 | 运行规则 |
| --- | --- | --- | --- |
| 1 · 高频巡检、监听与轻活 | **Pi + 本地 Qwen4**（主力机回环常驻 Splash 1.8.0；Qwen4-35B 原版 + DFlash2 草稿模型） | **私密**任务：`on_two_failures: stop`、`on_host_sleep: stop`（绝不出云）；**非私密**高频路由（`cooldown_check: true`）：两轮失败或主力开发机休眠时回退 **Pi + `opencode-go/deepseek-v4.1-flash`**（high） | 实际本地 Qwen4 负载几乎全走 Pi Agent 直接派活；7×24 Linux 机通过反向 SSH 隧道复用同一本地服务；不要把常驻服务与可选 `qwen4-batch` 模板混为一谈 |
| 2 · 常规编码、单测、脚本、浏览器/桌面操作与定时自动化 | **Pi + `opencode-go/deepseek-v4.1-flash`**（high） | 备选 **Agy + Gemini Helium**（high）；再备选 **Pi + 本地 Qwen4**（medium） | **17 条启用自动化**已于 2026-12-21 全部切至 Pi + DeepSeek |
| 3 · 复杂编码、架构与接口设计 | **Codex + `gpt-6.3-astra`**（high；禁用 Fast/priority 档） | 疑难排查反复无解时转 **Agy + `gemini-4-neon`**（xhigh） | 重型多表与容器集成测试（Docker、PostgreSQL、Playwright）交给 Codex，不放在轻量 Pi 路由上 |
| 4 · 前端设计、图片生成、视觉验收与独立复审 | **严格跨家族复审**：GPT（`gpt-6.3-astra` xhigh）与 Gemini（Agy `gemini-4-neon` xhigh） | 任一模型家族不可用时，以 **Agy + `claude-opus-5-5`**（high）兜底 | 不让单一模型家族成为唯一审查者；记录独立复审结论 |

**实测边界：** Pi + 轻量模型适合只读审查、巡检和短程原子活；复杂多表与容器集成测试实测明显慢于 Codex，因此这类重型验证任务分流到 Codex，轻量路由只做擅长的事。

## 4. 冷却熔断：`resume_at: null` 防止自动扣费

![冷却状态机与脱敏通道语义：available、cooling、exhausted；pi-openai 与 pi-google 为 null resume；agy-claude 定时重试](assets/03-cooldown.png)

冷却文件是脱敏 JSON 映射：每个通道键对应一个状态对象。没有确定重置时间的通道默认 `resume_at: null`，阻止自动扣费尝试；有明确重置时间的通道可在到期后自动探测恢复。原始失败日志、任务号与凭据绝不保存。

### 真实通道语义

| 通道 | 经核实的运行语义 | 护栏 |
| --- | --- | --- |
| `local-qwen4` | 本地回环常驻服务；无按量 API 费用 | 不受云端冷却跳过影响；本地容量与隐私边界仍生效 |
| `pi-openai`（Pi OpenAI 赠金通道） | 赠金耗尽；设为 `resume_at: null` | 防止自动续费/扣费；不自动重试；回退本地或备选路由 |
| `pi-google`（AI Studio 预付通道） | 赠金耗尽且预付透支触发 **HTTP 402** 后下线；已从活跃规则移除，仅保留冷却键作防误调护栏 | `resume_at: null`；绝不作为活跃通道路由 |
| `agy-claude` | 存在明确重置时间；到期自动尝试恢复 | `resume_at` 是最早探测时间下限；`check_at` 必须大于或等于它 |

### 归一化状态 Schema

| 字段 | 类型 | 必需 | 含义 |
| --- | --- | --- | --- |
| `status` | 字符串枚举 | 是 | `available`、`cooling` 或 `exhausted` |
| `resume_at` | ISO-8601 字符串或 `null` | 是（必须显式给出，值可为 `null`） | 最早探测时间下限；显式 `null` 表示不自动恢复并阻止自动扣费路径 |
| `updated_at` | ISO-8601 字符串 | 是 | 最近一次状态变更时间 |
| `check_at` | ISO-8601 字符串 | 否 | 可选的计划检查时间；存在时必须大于或等于 `resume_at` |
| `reason` | 短字符串 | 否 | 脱敏原因码，例如 `grant_exhausted`、`prepaid_overdraft_http_402` 或 `rate_limit_backoff`；绝不保存原始日志 |

状态机：

1. **`available`** — 通过预算与容量检查后允许正常路由。
2. **`cooling`** — 出错后进入定时退避。`resume_at` 是探测时间下限：在 `now >= resume_at` 且（若存在 `check_at`）`now >= check_at` 之前跳过该通道；到期后只允许一次半开探测。`check_at` 不得早于 `resume_at`。
3. **`exhausted`** — 额度用尽或硬失败。绝不盲目重试；当 `resume_at` 为 `null` 时，不允许自动重试或自动扣费。后续手动探测或带时间戳的重置可让通道恢复为 `available`。
4. **情况不明时 fail closed。** 状态文件缺失、不可读、格式错误或时间戳无法解析时，把计费通道视为不可用并保留本地路径。日志只记录元数据（时间、计数、耗时），不记录敏感信息。

可复制的示例在 [`examples/cooldown.example.json`](examples/cooldown.example.json)。它使用上述公开通道语义加一个通用本地常驻条目；时间戳只是示意数据，不是实时日志。验证脚本会按严格单文档 JSON 解析，拒绝重复键与非有限数，检查类型、枚举、时间戳格式与 `check_at >= resume_at`，并校验 `pi-openai` 与 `pi-google` 的 null-resume 护栏。

## 5. 路由矩阵、可选批处理模板与安装

[`examples/routing-matrix.example.yaml`](examples/routing-matrix.example.yaml) 编码了策略与 **7 条路由**：6 条活跃路由（`local-resident`、`public-high-frequency`、`routine-automation`、`complex-design`、`cross-family-review`、`heavy-build`）与 1 条预留路由（`colab-reserved`，状态 `reserved-not-in-production`）。每条路由都有唯一的 `match.task_kind`、明确的 `model_shape` 以及 `on_two_failures` / `on_host_sleep` 动作。私密 `local-resident` 路由把失败、休眠与回退全部设为 `stop` 且 `cooldown_check: false`，绝不出云；独立的非私密 `public-high-frequency` 路由设置 `privacy: public`、`cooldown_check: true`，两轮失败或主力机休眠时使用 `pi-deepseek`。13 个策略键记录 `fail_closed: true`、`max_cloud_retries: 0`、`coding_worker_max_per_bot: 5`、`read_only_research_review_unlimited: true`、`linux_heavy_build_concurrency_max: 2`、`require_cross_family_review: true`、`automations_switched_to_pi_deepseek: 17`、`high_frequency_fallback_when_primary_sleeps: deepseek-cloud`、`high_frequency_fallback_after_failed_rounds: 2`、`ephemeral_builder_shape: e2-standard-4`、`ephemeral_builder_status: deployment-accepted-stop-after-use`、`colab_status: reserved-not-in-production` 与 `qwen4_batch_status: accepted-not-in-production`。`templates.qwen4-batch` 条目记录 `accepted-not-in-production`、`one-acceptance-test-per-machine`、`optional-loopback-batch-reference` 与 `actual_local_load: pi-agent-direct-dispatch`。

**`qwen4-batch` 已验收但未投产。** 各机只有 1 条验收测试记录，保留为可选的回环批量参考模板，不是高频日常工作流；实际本地 Qwen4 负载几乎全部走 Pi Agent 直接派活。[`examples/qwen4-batch.example.py`](examples/qwen4-batch.example.py) 是脱敏可复制的模板：

- 接受含字符串 `id` 与 `text` 的 JSONL 行，或显式列出的 UTF-8 文件；
- 端点只允许回环地址，拒绝 URL userinfo、任意查询参数与 fragment，绕过代理并拒绝重定向；
- 以 OpenAI 兼容 chat completions 协议请求 `http://127.0.0.1:<port>/v1/chat/completions`，带 `response_format: {"type": "json_object"}` 与 `temperature: 0`；
- 用 `ThreadPoolExecutor`，并发严格限制在 `1`–`5`；
- 先请求 `reasoning_effort: "none"`，仅在内容类失败（`invalid_json`、`expected_object`、`missing_required_keys`）时以 `"low"` 重试一次，HTTP 与传输错误不重试；
- 拒绝 `NaN`/`Infinity`，要求结果为 JSON 对象并校验必需键子集；
- 拒绝响应外层及任意嵌套层的重复 JSON 键；
- 向 stderr 打印只含元数据的汇总（UTC 时间、总数、成功数、low 重试数、失败数、耗时秒），向 stdout 或输出文件写入逐行 JSONL 结果。

字段说明与可选用法见 [`examples/README.md`](examples/README.md)。

### 安装模板（fail-closed，不覆盖既有文件）

在 `L5-compute-routing/` 目录下使用任意 POSIX `sh` 执行（不使用 Bash 专属数组）。一次性预检会在任何其他命令替换或写入之前拒绝 `HOME`、`XDG_CONFIG_HOME`、`XDG_DATA_HOME`、`PWD` 与源路径变量中的原始换行；检查全部 3 个源文件（含每个源文件路径从当前目录起的每一级路径是否含软链接），以及全部目标、父级和子级路径：源文件必须存在且可读，目录路径不得包含软链接且必须具备搜索与写权限，已存在文件或软链接一律拒绝。文件在 `umask 077` 下排他创建；任何写入或 chmod 失败都会先回滚本次已创建的全部文件，再按创建顺序的逆序删除本次新建的所有空目录，并返回非零。绝不覆盖已有配置。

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

### 可选模板用法

```sh
# 查看可选批处理模板 CLI 选项
python3 examples/qwen4-batch.example.py --help

# 离线检查模板语法与 CLI；不会发起模型调用
python3 -B examples/qwen4-batch.example.py --help

# 仅在本地回环端点可用时执行可选批量运行
printf '%s\n' '{"id":"doc-1","text":"Short source text"}' \
  | python3 examples/qwen4-batch.example.py \
      --input - --prompt 'Extract the main topic as JSON.' \
      --schema topic --concurrency 5
```

不要把 `--endpoint` 指向远端主机；模板按设计拒绝非回环端点。`qwen4-batch` 是可选参考模板，不是常驻 Splash 服务，也不是日常工作流。云端所需的凭据应保存在客户端自身的凭据存储中，绝不能写进本归档、`cooldown.json`、路由矩阵或云端 Notebook。

## 6. 重型构建、弹性溢出与预留项

![常驻 Linux 机并发上限 2、按需临时云端构建机、已验收未投产的批处理模板与预留的 Colab GPU/TPU](assets/04-workflow.png)

| 项目 | 状态 | 运行规则 |
| --- | --- | --- |
| Worker 池 | 日常活跃 | 单 Bot 编码 Worker 最多 **5 个**；只读、调研与审查不受该上限限制 |
| 常驻 Linux 机重型构建 | 日常活跃 | 7×24 常驻 Linux 机上的重型构建与全量测试（Docker、PostgreSQL、Playwright）同时不超过 **2 个** |
| 临时云端构建机溢出 | 仅按需，已完成部署验收 | 例如 `e2-standard-4` 规格备选机，仅当工作超出常驻上限时启动；用完即停、平时关机；不是常驻算力集群 |
| `qwen4-batch` 回环批量模板 | 已验收，未投产 | 各机 1 条验收测试记录；可选参考模板，不在日常路由中 |
| Colab GPU/TPU | **仅预留，未投产** | 持有订阅额度、已安装官方 `google-colab-cli` 0.8.0 与调研指南；**无活跃会话、无已完成实验、无日常调用** |

运行闭环：

1. **先读通道状态。** 任何计费路由先遵守冷却规则：`resume_at: null` 表示不自动重试；带时间戳则允许到期后按计划探测。`pi-google` 因赠金耗尽且预付透支触发 HTTP 402 后下线，继续从活跃规则移除，仅保留冷却键作防误调护栏。
2. **按实测边界与隐私路由。** **私密**任务的高频巡检留在本地 Pi + Qwen4，失败与主机休眠动作均为 `stop`，绝不出云；**非私密**高频任务在两轮失败或主力机休眠时切到 Pi + `opencode-go/deepseek-v4.1-flash`（high），且该公开路由受冷却门控。常规自动化同样走 Pi + `opencode-go/deepseek-v4.1-flash`（17 条自动化已于 2026-12-21 切换）；复杂编码与架构走 Codex + `gpt-6.3-astra`；视觉与独立复审走 GPT × Gemini 跨家族，`claude-opus-5-5` 兜底。
3. **关注本地容量。** 本地常驻推理仅回环监听，256K 上下文、INT8 KV、空闲 2 分钟自动卸载权重；7×24 Linux 机通过反向 SSH 隧道复用，并在主力开发机休眠时仅为公开高频任务自动回退云端 DeepSeek。
4. **分层限制并发并弹性溢出。** 单 Bot 最多运行 5 个编码 Worker；只读、调研与审查不受此限。常驻 Linux 机重型构建并发保持 2；仅溢出时启动 `e2-standard-4` 规格备选临时云端构建机，用完即停、平时关机。
5. **确定性验证并保持复审独立。** 运行测试、必需字段检查、`git diff --check`、`git show --check` 与 [`verify.sh`](verify.sh)；跨家族复审与生成分离。
6. **不要用措辞把预留项升级成日常。** Colab GPU/TPU 在当前运行方式下无活跃会话、无已完成实验；`google-colab-cli` 能力参考（GPU `T4`、`L4`、`G4`、`H100`、`A100`；TPU `v5e1`、`v6e1`）仅记录给未来经批准的评估，不声称任何 GPU 吞吐或价格。

## 7. 验证

[`verify.sh`](verify.sh) 输出英文 `PASS` / `SKIP` / `FAIL` 行。隐私扫描最先运行，同时检查文本内容与相对文件名；违规只报告脱敏后的文件序号、行号与类别，绝不回显匹配原文、注入词或文件名。Python 检查使用显式判断而不是 `assert`，因此在 `PYTHONOPTIMIZE=1` 下同样严格。

```bash
cd L5-compute-routing
./verify.sh

# 使用优化模式重复检查（assert 不会被剥离，因为脚本不使用 assert）
PYTHONOPTIMIZE=1 ./verify.sh

# 可选的隐私禁词注入（不会存入仓库）
L5_PRIVACY_DENYLIST="private-term" ./verify.sh
L5_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh

# 也接受通用别名
DENYLIST="private-term" ./verify.sh
```

脚本需要 `bash`、`python3` 与 `ruby`（用于真实 YAML 解析与类型校验）。可离线检查的项目：

- 隐私扫描前置：绝对用户路径、家目录私有路径、私钥块、类 token 密钥、凭据赋值、Bearer token、邮箱地址、非回环 IPv4 地址、压缩或完整 IPv6 地址、敏感 JSON 键且值非空、重复 JSON 键、非有限 JSON 常量与外部注入禁词。外部禁词清单文件为软链接时拒绝；归档中的软链接条目（含悬空链接）由清单检查拒绝且不回显文件名。因为本地端点契约必须使用回环地址，`127.0.0.1`、`::1` 与 `localhost` 等回环字面量被允许；其他 IP 地址仍会被拒绝。
- 精确清单：共 16 个文件（3 个根文档/脚本、4 个示例文件、9 个配图相关文件，含 `assets/README.md`）。
- 严格 JSON 解析与冷却表类型校验：拒绝重复键及 `NaN`/`Infinity`；检查 4 个示例通道条目（`local-qwen4`、`pi-openai`、`pi-google`、`agy-claude`）、先做字符串类型检查再判断合法状态枚举（数组或其他类型会得到简洁错误且无 Traceback）、ISO-8601 时间戳或 `null`、必需的 `status`、`updated_at` 以及每条必须显式存在的 `resume_at` 键（值可为显式 `null`，缺键即失败）、`check_at >= resume_at`、纳秒精度时间元组，以及 `pi-openai`/`pi-google` 的 null-resume 护栏与 `agy-claude` 的明确定时恢复。
- 严格单文档 YAML 解析与路由矩阵类型校验：拒绝额外文档与任何重复键，`version` 与策略计数必须是整数；检查 13 个策略键（含单 Bot 编码 Worker 上限 5、Linux 重型构建并发上限 2、两轮失败回退、`e2-standard-4` 临时构建机规格）、7 条路由（6 条活跃加 1 条 `colab-reserved`，状态 `reserved-not-in-production`）、唯一的 `match.task_kind`、锁定的 `model_shape`（严拒已停用 `pi-google` 或未投产 `colab-production` 混入活跃路由）、显式 `on_two_failures`/`on_host_sleep` 动作以及 `templates.qwen4-batch` 的 `accepted-not-in-production` 状态与 `actual_local_load: pi-agent-direct-dispatch`；私密路由必须指向 `local-qwen4`、保持 `cooldown_check: false` 且失败/休眠/回退全部为 `stop`，而 `public-high-frequency` 必须为非私密、`cooldown_check: true` 并使用云端 DeepSeek 动作。
- 可选批处理模板的 Python 编译与离线单元测试：编译与 AST 检查把警告视为错误，并拒绝敏感变量、键、关键字参数与函数参数默认值赋值，不回显源码、测试值或路径；回环守卫接受回环并拒绝非回环主机、查询参数与 fragment；严格 JSON 拒绝 `NaN`、重复键与缺失必需键，响应外层及任意层重复键也会被拒绝；内容失败时 effort 从 `none` 升级到 `low`，传输失败不重试。`bash -n` 检查 `verify.sh`。
- 全英文检查：代码、配置、脚本、`README.md`、`assets/README.md` 与 `examples/README.md` 不得含中文；只有 `README-zh.md` 可以包含中文。
- PNG 配图：精确 8 个文件，均为 `1080 × 1440`，chunk CRC 有效，不含 `tEXt`/`iTXt`/`zTXt` 元数据，`IEND` 严格结束且之后 0 字节。
- Markdown 链接与 README 引用：`README.md`、`README-zh.md`、`assets/README.md` 与 `examples/README.md` 中的所有相对链接都必须可解析；`README.md` 引用 4 张英文 PNG，`README-zh.md` 引用 4 张中文 PNG，`assets/README.md` 列出全部 8 张，双语 README 引用相同的非 PNG 示例文件，且两份 README 的 fail-closed POSIX 安装脚本必须字节完全一致。

手动 `SKIP` 项（不计为通过）：

- **本地实时常驻推理：** Splash 1.8.0 + Qwen4-35B + DFlash2 回环常驻服务是真实运行项（实际本地负载几乎全走 Pi Agent 直接派活），但本归档不调用它；可选批处理模板只用假 opener 做离线测试。
- **云端服务商调用：** 需要仓库之外的凭据；本归档不含密钥，也不调用任何服务商。
- **Colab GPU/TPU 实跑与基准：** 仅预留未投产，无活跃会话、无已完成实验与日常调用；不声称账号数据、实时延迟、吞吐或价格。
- **Pi、Codex、Agy 与 qwen4-batch 端到端路由：** 模型/服务商配置与凭据留在归档之外；可选 `qwen4-batch` 模板已验收但未投产，仅各机 1 条验收测试记录。

## 8. 隐私、归属与范围

本归档不包含任何凭据、API Key、token、私钥、绝对用户路径、私有仓库名、内部主机名、非回环 IP 地址、个人邮箱或任务号。机器统一只写为**主力开发机（M3 Max 64GB）**、**7×24 常驻 Linux 机**与**按需临时云端构建机**。8 张 PNG 也不含文本元数据块。与实际配置相比的脱敏处理：

- **本地常驻推理：** 只记录公开模型 id、回环协议、256K 上下文、INT8 KV、空闲 2 分钟卸载与反向 SSH 复用模式；不含主机名、IP、密钥或个人路径。
- **冷却状态：** 使用公开通道语义（`pi-openai`、`pi-google`、`agy-claude`）加通用 `local-qwen4` 条目；原始失败日志、任务号与凭据均省略。
- **云端与模型配置：** 不包含任何服务商端点、账号 id、账单信息、API Key 或 token。模型名称、effort 等级、脱敏的 HTTP 402 通道事件、并发上限与通用 `e2-standard-4` 临时规格只用于描述已核实的路由事实。
- **Colab：** 只记录预留状态与已安装的公开 CLI 版本（0.8.0）及指南引用；不归档账号邮箱、会话 id、OAuth 配置、配额余额或 Notebook 输出。
- **`qwen4-batch`：** 头部与文档标注已验收未投产；只包含脱敏模板逻辑。
- **配图：** 8 张 PNG 均由本地中性矢量图生成，不含账号名、私有路径、主机名、密钥、设备标识、外部链接或二维码。

### 上游归属

- **Splash 1.8.0、Qwen4、MLX 与 DFlash2：** Splash 是主力开发机上观察到的常驻模型服务；`mlx-community/Qwen4-35B-A3B-4bit` 与 `incoai/Qwen4-35B-A3B-DFlash2` 仅以公开模型 id 引用。本归档与这些项目没有关联或背书关系。
- **Pi、Agy 与 Codex：** 仅作为上述已核实路由分层中的本地 Agent/工具表面被提及；配置、凭据与服务商账号留在归档之外。
- **DeepSeek、GPT、Gemini 与 Claude：** 模型/服务商名称仅按其公开路由名称引用；不包含账号数据或密钥。
- **Google Colab CLI：** 引用已安装公开版本 0.8.0 与文档中的加速器类别；在本归档中仅预留未投产，不包含 Colab 账号数据。
- **文档中出现的其他工具名：** Python、JSON、YAML、MLX、OpenAI 兼容 chat completions、Git 与 Markdown 仅作为名称引用。本归档与这些项目没有关联或背书关系。

## 文件布局

```text
L5-compute-routing/
├── README.md                          # 英文主说明
├── README-zh.md                       # 中文对照说明
├── verify.sh                          # 隐私优先的验证脚本
├── assets/
│   ├── README.md                      # 8 张配图说明
│   ├── 01-cover.png                   # 总览（中文）
│   ├── 01-cover-en.png                # 总览（英文）
│   ├── 02-routing.png                 # 四层分工（中文）
│   ├── 02-routing-en.png              # 四层分工（英文）
│   ├── 03-cooldown.png                # 冷却熔断（中文）
│   ├── 03-cooldown-en.png             # 冷却熔断（英文）
│   ├── 04-workflow.png                # 构建、边界与预留项（中文）
│   └── 04-workflow-en.png             # 构建、边界与预留项（英文）
└── examples/
    ├── README.md                      # 示例与字段说明
    ├── cooldown.example.json          # 脱敏冷却状态示例
    ├── routing-matrix.example.yaml    # 6 条路由策略（含预留状态）
    └── qwen4-batch.example.py         # 可选回环批处理模板（已验收，未投产）
```

[MIT license](../LICENSE)

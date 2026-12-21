# L4 · 文件、配置与 Git

[English](README.md) | [中文](README-zh.md)

[← Part 0 · 七层全景图](../README.md)

L4 是这套工具栈里的文件、配置与 Git 层：**为什么大多数手写代码停下之后，Neovim（LazyVim）与 Lazygit 还留着**、**归档的 Neovim 配置实际包含什么**，以及**Lazygit 如何用原生默认值完成日常 Git 操作**。这是一个刻意保持轻量、低频、高确定性的层级。现在大部分工作以最终结果的形式交付验收，只有文档和配置偶尔需要精确修改，Git 状态也需要一个可靠的全局视图。

**配图顺序** · 01 总览 → 02 Neovim → 03 Lazygit → 04 工作流

![后写代码工具栈里的 Neovim 与 Lazygit：LazyVim 配置结构、Lazygit 原生默认值与轻量工作流](assets/01-cover.png)

## 1. 为什么现在还留着 Neovim 和 Lazygit

工作方式的变化比工具清单更大。代码修改现在大多由 Agent 产出，验收看的是最终呈现效果，而不是逐行手审 Diff。留下这两个老工具，是因为它们仍在做范围很窄、确定性很高的事情：

- **Neovim（LazyVim）只是偶尔打开，不是日常主力。** 当文档或配置需要精确到字符的修改时才会用到它：带 Glow 预览的 Markdown、Lua 键位、JSON 锁文件、TOML 格式化设置或 YAML 基线。LazyVim 保留了熟悉的编辑词汇，不需要重新搭一套编辑器。
- **Lazygit 仍然每天都在用。** 暂存、查看状态、提交、修补、贮藏（stash）、抓取、拉取、推送、撤销，以及查看分支和提交历史，都在一个终端界面里完成。它直接展示仓库状态，不需要背诵 Git 参数。
- **低频、高确定性。** 两者都不试图成为工作流中心；它们本地、确定、随时可以离开，只在 Agent 产出需要小幅手改或需要一次清晰 Git 操作时发挥作用。

归档配置忠于实际使用状态，仅移除个人路径并把注释统一成英文。确切清单与数量由 [`verify.sh`](verify.sh) 校验。

## 2. Neovim 与 LazyVim 配置

![Neovim 与 LazyVim 结构：26 个配置文件、45 个锁定插件、18 个 extras、自定义键位与 Glow 预览](assets/02-neovim.png)

[`nvim/`](nvim/) 目录镜像实际 Neovim 配置树的 26 个文件：1 个 `init.lua`、1 个锁文件、1 个 LazyVim extras 文件、格式化与 Lua 语言服务器设置、6 个配置模块、10 个插件 spec 文件和 2 个 headless 测试。运行数据、下载的插件与 `.DS_Store` 不包含在内。

### 实查配置统计

| 项目 | 数量 | 说明 |
| --- | --- | --- |
| 配置文件 | 26 | 含 19 个 Lua 文件、3 个 JSON 文件、1 个 TOML 文件、1 个保留的 starter `.gitignore`，以及保留的 LazyVim starter `README.md` 与 `LICENSE` |
| 锁定插件 | 45 | [`nvim/lazy-lock.json`](nvim/lazy-lock.json) 中每一项都固定了分支与 40 位 commit |
| LazyVim extras | 18 | 1 个 AI、1 个格式化、14 个语言、1 个 lint 与 1 个 VS Code extra |
| 配置模块 | 6 | `nvim/lua/config/` 下的启动、选项、键位、自动命令、Rex 导航与 VS Code 键位 |
| 插件 spec 文件 | 10 | 9 个启用 spec，加上被 `if true then return {} end` 禁用的 [`example.lua`](nvim/lua/plugins/example.lua) |
| 全局选项覆盖 | 5 | PHP LSP、Python LSP、Python ruff、Rust 诊断与 ESLint 自动格式化 |
| 普通 Neovim 自定义键位 | 5 | 1 个 Markdown 预览开关，加上动态生成的 4 个 Rex 边缘方向键 |
| VS Code 分支键位 | 43 | 仅当 `vim.g.vscode` 设置时从 [`vscode_keymaps.lua`](nvim/lua/config/vscode_keymaps.lua) 加载 |
| Headless 测试 | 2 | 完整 LazyVim 启动测试（仅手动，存在未解决的退出码异常）与 mock 的 Rex 边缘导航测试（仅左右方向） |

### 启动结构

| 文件 | 作用 |
| --- | --- |
| [`nvim/init.lua`](nvim/init.lua) | 选择入口：设置 `vim.g.vscode` 时加载 `config.vscode_keymaps`，否则加载 `config.lazy`。设置 `clipboard=unnamedplus`，并在 `InsertLeave`、`BufCreate`、`BufEnter`、`BufLeave` 时切回 macOS ABC 输入法。实际配置写死 Homebrew 的 `im-select` 路径；本归档从 `PATH` 查找 `im-select`，未安装时跳过自动命令。 |
| [`nvim/lua/config/lazy.lua`](nvim/lua/config/lazy.lua) | 引导 `lazy.nvim`，导入 `LazyVim/LazyVim` 与本地 `plugins`，保留 `lazy = false` 与 `version = false`，配色回退到 `tokyonight`，开启不弹通知的更新检查，并禁用 `gzip`、`tarPlugin`、`tohtml`、`tutor`、`zipPlugin` 运行时插件。 |
| [`nvim/lua/config/options.lua`](nvim/lua/config/options.lua) | 5 个 LazyVim 全局覆盖：`lazyvim_php_lsp = "intelephense"`、`lazyvim_python_lsp = "pyright"`、`lazyvim_python_ruff = "ruff"`、`lazyvim_rust_diagnostics = "rust-analyzer"` 与 `lazyvim_eslint_auto_format = true`。 |
| [`nvim/lua/config/autocmds.lua`](nvim/lua/config/autocmds.lua) | 空占位文件；LazyVim 默认自动命令组继续生效。 |
| [`nvim/lua/config/keymaps.lua`](nvim/lua/config/keymaps.lua) | 添加 `<leader>mp` 开关终端分屏里的双栏 Glow Markdown 预览，保存 `*.md` 时通过 `BufWritePost` 刷新，并在 `REX_SESSION` 非空时加载 Rex 边缘导航。 |
| [`nvim/lua/config/rex_navigation.lua`](nvim/lua/config/rex_navigation.lua) | 将 `<C-h>`、`<C-j>`、`<C-k>`、`<C-l>` 映射为先切换 Neovim 窗口；在 Rex 内到达布局边缘时调用 `rex focus -s "$REX_SESSION" left\|down\|up\|right`，超时 2 秒。 |
| [`nvim/lua/config/vscode_keymaps.lua`](nvim/lua/config/vscode_keymaps.lua) | VS Code 扩展分支的 43 个映射：`Space` 作为 leader，快速打开、保存、关闭、终端、资源管理器、LSP 格式化/符号/重命名/注释、诊断与改动导航、`<leader>gg` 切换 `lazygit-vscode.toggle`、标签页、折叠、分屏焦点与剪贴板。 |
| [`nvim/lazyvim.json`](nvim/lazyvim.json) | 记录 18 个 LazyVim extras（见下方列表）。 |
| [`nvim/lazy-lock.json`](nvim/lazy-lock.json) | 锁定 45 个插件，包括 LazyVim、`lazy.nvim`、`blink.cmp`、`blink-copilot`、`copilot.lua`、`conform.nvim`、`nvim-jdtls`、`mini.icons`、`nvim-lint`、`nvim-treesitter`、`vim-tmux-navigator` 与 `which-key.nvim`。 |
| [`nvim/stylua.toml`](nvim/stylua.toml) | Lua 格式化：Spaces、缩进宽度 2、列宽 120。 |
| [`nvim/.neoconf.json`](nvim/.neoconf.json) | 启用 `neodev` 库与插件，以及 `lua_ls` 的 `neoconf` 插件设置。 |
| [`nvim/tests/rex-navigation.lua`](nvim/tests/rex-navigation.lua) | Headless 测试，mock `vim.system` 并使用合成的测试 `REX_BIN_DIR`：在隔离 Neovim 中加载 `config.keymaps`，通过 `maparg` 断言 `<C-h>`、`<C-j>`、`<C-k>`、`<C-l>` 四个 Rex 方向映射实际存在，再校验内部窗口切换、左右方向 Rex 边缘调用以及非 Rex 环境下的无操作（导航调用只覆盖左右方向，不含上下）。 |
| [`nvim/tests/rex-lazyvim.lua`](nvim/tests/rex-lazyvim.lua) | 完整 LazyVim 启动检查：确认 Rex 内禁用 `vim-tmux-navigator`，且 `<C-h>` 保留 Rex 描述。保留为仅手动测试（需要完整 LazyVim 运行时与 `REX_SESSION`）：在离线临时环境复测时断言打印 passed、`VimLeavePre` 见退出值 0，但进程偶发退出码 1；原因未定，尚无证据归因于 `VimLeavePre` 事件。该问题尚未解决，因此不计为稳定通过。 |

### LazyVim extras（18 个）

- **AI：** `ai.copilot`
- **格式化：** `formatting.prettier`
- **语言（14 个）：** `go`、`java`、`json`、`markdown`、`php`、`prisma`、`python`、`rust`、`sql`、`tailwind`、`toml`、`typescript`、`vue`、`yaml`
- **Lint：** `linting.eslint`
- **编辑器：** `vscode`

### 插件 spec（10 个文件）

| Spec | 定制内容 |
| --- | --- |
| [`blink.lua`](nvim/lua/plugins/blink.lua) | `blink.cmp` 补全源：`lsp`、`path`、`snippets`、`buffer`、`lazydev`；`lazydev` provider 的 `score_offset = 100`。 |
| [`conform.nvim.lua`](nvim/lua/plugins/conform.nvim.lua) | 通过 `conform.nvim` 在保存时格式化：Rust 使用 `rustfmt`。 |
| [`java.lua`](nvim/lua/plugins/java.lua) | `nvim-jdtls`：当命令以 `java` 开头时插入 `-Djava.awt.headless=true`，避免 macOS 误报“未响应”。 |
| [`lsp.lua`](nvim/lua/plugins/lsp.lua) | `lua_ls` 工作区设置，`checkThirdParty = false`；实际配置中的本地注释目录在此省略，归档的 `library` 列表为空。 |
| [`mason.nvim.lua`](nvim/lua/plugins/mason.nvim.lua) | 确保安装 13 个工具：`stylua`、`shfmt`、`black`、`hadolint`、`goimports`、`gofumpt`、`gomodifytags`、`impl`、`delve`、`markdownlint-cli2`、`markdown-toc`、`phpcs` 与 `php-cs-fixer`。 |
| [`mini.icons.lua`](nvim/lua/plugins/mini.icons.lua) | 为 `.go-version` 与 `gotmpl` 自定义图标。 |
| [`nvim-lint.lua`](nvim/lua/plugins/nvim-lint.lua) | 可选的 `nvim-lint` spec，PHP linter 表为空。 |
| [`nvim-treesitter.lua`](nvim/lua/plugins/nvim-treesitter.lua) | 确保额外安装 13 个 parser：`php`、`dockerfile`、`go`、`gomod`、`gowork`、`gosum`、`json5`、`prisma`、`ninja`、`rst`、`rust`、`ron` 与 `java`。 |
| [`tmux-navigator.lua`](nvim/lua/plugins/tmux-navigator.lua) | 在非 Rex 环境启用 `vim-tmux-navigator`，共 5 个键位；`REX_SESSION` 非空时返回 `enabled = false`，并设置 `tmux_navigator_no_wrap = 1`。 |
| [`example.lua`](nvim/lua/plugins/example.lua) | 被禁用的 LazyVim starter 示例，仅保留作参考。 |

### 日常 Neovim 键位

| 键位 | 来源 | 作用 |
| --- | --- | --- |
| `<leader>mp` | [`keymaps.lua`](nvim/lua/config/keymaps.lua) | 开关 Markdown Glow 分屏预览；保存缓冲区时自动刷新。 |
| `Ctrl+H` / `Ctrl+J` / `Ctrl+K` / `Ctrl+L` | [`rex_navigation.lua`](nvim/lua/config/rex_navigation.lua) | 先在 Neovim 分屏之间移动；到达最外层边缘时按方向切到相邻 Rex 窗格。仅在 Rex 会话内生效。 |
| `<leader>gg` / `<leader>gG` | LazyVim 默认 | 当 `lazygit` 在 `PATH` 中时，在 Git 根目录或当前工作目录打开 Lazygit。不是本归档的自定义映射。 |
| VS Code 分支中的 `<leader>gg` | [`vscode_keymaps.lua`](nvim/lua/config/vscode_keymaps.lua) | 开关 `lazygit-vscode` 扩展面板。 |
| `Space` | 两个分支的 leader 键 | 本地映射前缀；VS Code 分支把 leader 与 local leader 都设为 `Space`。 |

leader 键为 `Space`；除此之外保留 LazyVim 默认映射。完整的 43 条 VS Code 映射表存放在 [`vscode_keymaps.lua`](nvim/lua/config/vscode_keymaps.lua)，这里不再重复。

## 3. Lazygit 配置与键位

![Lazygit 基线与核心键位：空的现有配置、原生自适应主题、无自定义命令与日常按键](assets/03-lazygit.png)

实际 Lazygit 配置为空：生效的 `config.yml` 是 **0 字节**，私有配置集合里也没有 Lazygit 目录。因此 Lazygit 完全运行在内置默认值上，**没有自定义主题**，**没有自定义命令**。归档的 [`lazygit/config.yml`](lazygit/config.yml) 是脱敏基线，所有值与本机 Lazygit 0.66.2 执行 `lazygit -c` 打印的默认值一致；加载它不会改变任何行为。`state.yml` 与缓存的 PR 元数据等运行文件不包含在内。

### 生效基线

| 区域 | 归档基线值 |
| --- | --- |
| 主题 | 自适应 `colorScheme: auto`，默认蓝、绿、青、红强调色；圆角边框；启用文件树、随机提示与提交长度显示 |
| 侧栏 | 5 个面板：Status、Files、Branches、Commits、Stash；`sidePanelWidth: 0.3333` |
| Git 行为 | 启用 `autoFetch`、`autoRefresh`、`autoDetectExternalChanges` 与 `fetchAll`；`signOff: false`；提交信息在 72 列换行 |
| 刷新 | 刷新 10 秒、抓取 60 秒、外部变更检查 2 秒 |
| 自定义命令 | `customCommands: []` —— 0 条 |
| 退出 | `confirmOnQuit: false` |

### 核心 Lazygit 键位（原生默认）

| 上下文 | 按键 | 动作 |
| --- | --- | --- |
| 全局 | `?` | 打开键位菜单 |
| 全局 | `q` / `Q` | 退出 / 退出但不切换目录 |
| 全局 | `Tab` / `Shift+Tab` | 下一个 / 上一个侧栏面板 |
| 全局 | `1`–`5` | 跳到 Status、Files、Branches、Commits、Stash |
| 全局 | `0` | 聚焦主视图 |
| 全局 | `h` / `l` | 上一个 / 下一个区块 |
| 全局 | `j` / `k` | 下一项 / 上一项 |
| 全局 | `Enter` | 进入选中项或确认 |
| 全局 | `P` / `p` | 推送 / 拉取 |
| Files | `Space` | 暂存或取消暂存所选文件 |
| Files | `a` | 暂存或取消暂存全部文件 |
| Files | `d` | 打开所选文件的丢弃选项菜单 |
| Files | `d` → `x` | 丢弃所选文件的全部改动（在丢弃菜单内） |
| Files | `c` / `C` / `A` | 提交 / 带编辑器提交 / 修补上一次提交 |
| Files | `s` / `S` | 贮藏全部改动 / 查看贮藏选项 |
| Files | `f` / `r` | 抓取 / 刷新文件列表 |
| 本地分支 | `Space` | 检出所选分支 |
| 本地分支 | `c` / `r` / `R` | 按名称检出 / rebase / 重命名分支 |
| 本地分支 | `M` | 合并进当前分支 |
| 本地分支 | `f` | 从 upstream 快进所选分支（fast-forward） |
| 本地分支 | `u` | 查看 upstream（上游）选项 |
| Remotes | `f` | 从远端抓取更新 |
| Commits | `p` | 仅在 rebase 中标记所选提交为 pick |
| Commits | `r` / `g` | 重写提交信息（reword）/ 查看 reset 选项 |
| Commits | `i` / `C` / `V` | 开始交互式 rebase / 复制 cherry-pick / 粘贴提交 |
| 通用 | `z` / `Z` | 撤销 / 重做 |
| 通用 | `:` | 执行 Shell 命令 |
| 通用 | `m` | 查看合并 / rebase 选项 |
| 通用 | `W` | 查看 diff 选项 |
| 通用 | `@` | 查看命令日志选项 |
| 通用 | `[` / `]` | 上一个 / 下一个标签页 |
| 通用 | `+` / `_` | 下一个 / 上一个屏幕模式 |

这些键位都是 Lazygit 默认值，不是自定义绑定。因为实际配置没有覆盖它们，所以全新安装的 Lazygit 也使用同一套按键。

## 4. 工作流与层级衔接

![从 Rex 到 Neovim、Lazygit 与本地校验的轻量闭环，以及与 L1、L3、L5 的衔接](assets/04-workflow.png)

闭环刻意保持短小且完全在本地：

1. **在 Rex（L3）里打开。** 从项目所在的 Rex 会话开始。Neovim 运行在 Rex 窗格内，`REX_SESSION` 与 `REX_BLOCK` 已经就绪。
2. **只改需要精确处理的内容（L4）。** 在 Neovim 中打开文档或配置。用 `<leader>mp` 打开 Markdown Glow 预览，保存时刷新。`<C-h/j/k/l>` 在 Neovim 分屏之间移动，只有到达边缘时才跨到相邻 Rex 窗格。
3. **用 Lazygit（L4）处理 Git。** 从终端或在 Neovim 里按 `<leader>gg` 打开 Lazygit。在一个界面里查看状态、暂存、提交、修补、贮藏、抓取、拉取、推送、撤销或检查提交。
4. **本地校验。** 提交本归档改动前运行 [`./verify.sh`](verify.sh)：先检查隐私，再检查配置语法与统计、Rex 导航 headless 测试、8 张配图与双语 README。

### 与其他层的衔接

| 层级 | 与 L4 的关系 |
| --- | --- |
| L1 · 系统键位与无鼠标控制 | 只提供按住 `Space` 的物理习惯与 `HJKL` 导航约定；`leader` 键本身由编辑器自身定义（`vscode_keymaps.lua` 中的 `vim.g.mapleader = " "` 与 LazyVim 默认），不是 L1 提供的。L4 不新增键盘固件或系统改键。 |
| L2 · Hammerspoon 桌面控制中心 | L2 的可选 Neovim 快捷键来源使用旧版 `keymap(...)` / `action('...')` 解析器，无法可靠提取当前映射：读不到用 `vim.keymap.set` 与函数定义的 `<leader>mp`，并把 34 条表格式 VS Code 映射误读为 `v`。在该解析器更新前，L2 联动只能视为尽力而为。 |
| L3 · Rex 终端与远程会话 | Rex 负责会话与窗格，Neovim 运行在其中。[`rex_navigation.lua`](nvim/lua/config/rex_navigation.lua) 把边缘移动转交给 `rex focus`，并在 Rex 内禁用 `vim-tmux-navigator`，避免 `Ctrl+H/J/K/L` 被处理两次。 |
| L5 · 模型路由 | LazyVim 的 `ai.copilot` extra 加上锁文件里的 `blink-copilot` 与 `copilot.lua`，提供可选的 Blink 补全。L4 不保存任何凭据、端点或路由表；认证留在归档之外。 |

L4 本身不发起模型调用，也不保存 API 配置。它只是其他位置产出内容之后的本地编辑与 Git 操作界面。

### 使用归档配置

把目录复制到标准配置位置。macOS 上 Lazygit 读取 `~/Library/Application Support/lazygit/config.yml`；Linux 上读取 `${XDG_CONFIG_HOME:-$HOME/.config}/lazygit/config.yml`。Neovim 目录使用 `${XDG_CONFIG_HOME:-$HOME/.config}/nvim/`。下面的安装片段会在任何写入前对两个目标及各自父目录做一次性合并预检；遇到已存在路径、软链接、非目录或不可写父目录都会立即报错退出（`set -e`），并提示手工合并而不是覆盖。

```sh
(
  set -e

  refuse() {
    printf '%s\n' "$1" >&2
    exit 1
  }

  check_parent_writable() {
    check_path="$1"
    while [ ! -e "$check_path" ] && [ ! -L "$check_path" ]; do
      next_path=$(dirname "$check_path")
      if [ "$next_path" = "$check_path" ]; then
        break
      fi
      check_path="$next_path"
    done
    if [ -L "$check_path" ] || [ ! -d "$check_path" ] || [ ! -w "$check_path" ]; then
      return 1
    fi
    return 0
  }

  xdg_config="${XDG_CONFIG_HOME:-$HOME/.config}"
  nvim_dst="$xdg_config/nvim"
  if [ "$(uname -s)" = "Darwin" ]; then
    lazygit_dir="$HOME/Library/Application Support/lazygit"
  else
    lazygit_dir="${XDG_CONFIG_HOME:-$HOME/.config}/lazygit"
  fi
  lazygit_cfg="$lazygit_dir/config.yml"

  # Preflight both destinations and parent directories before any writes.
  if [ -e "$nvim_dst" ] || [ -L "$nvim_dst" ]; then
    refuse "Refusing to install: $nvim_dst already exists or is a symlink; merge manually."
  fi
  if [ -e "$xdg_config" ] || [ -L "$xdg_config" ]; then
    if [ -L "$xdg_config" ] || [ ! -d "$xdg_config" ] || [ ! -w "$xdg_config" ]; then
      refuse "Refusing to install: $xdg_config must be a writable real directory; merge manually."
    fi
  elif ! check_parent_writable "$xdg_config"; then
    refuse "Refusing to install: $xdg_config has no writable parent directory; merge manually."
  fi
  if [ -e "$lazygit_cfg" ] || [ -L "$lazygit_cfg" ]; then
    refuse "Refusing to install: $lazygit_cfg already exists or is a symlink; merge manually."
  fi
  if [ -e "$lazygit_dir" ] || [ -L "$lazygit_dir" ]; then
    if [ -L "$lazygit_dir" ] || [ ! -d "$lazygit_dir" ] || [ ! -w "$lazygit_dir" ]; then
      refuse "Refusing to install: $lazygit_dir must be a writable real directory; merge manually."
    fi
  elif ! check_parent_writable "$lazygit_dir"; then
    refuse "Refusing to install: $lazygit_dir has no writable parent directory; merge manually."
  fi

  # All preflight checks passed; writes fail fast because set -e is active.
  mkdir -p "$xdg_config"
  cp -R nvim "$nvim_dst"
  mkdir -p "$lazygit_dir"
  cp lazygit/config.yml "$lazygit_cfg"
)
```

归档的 `lazygit/config.yml` 是可选的，因为内容与原生默认值一致；它适合作为文档，或在需要显式记录默认值时作为起点。`im-select` 同样是可选的：没有它时，Neovim 直接跳过输入法自动命令。

## 5. 验证

[`verify.sh`](verify.sh) 输出英文 `PASS` / `SKIP` / `FAIL` 行。隐私扫描最先执行，同时检查文本内容与文件名；违规只报告脱敏后的文件序号、行号与类别，绝不回显匹配原文、注入词或文件名。解析与 IO 错误同样只输出类别与行号 / 项编号。Python 检查使用显式判断而不是 `assert`，因此在 `PYTHONOPTIMIZE=1` 下同样严格生效。

```bash
cd L4-neovim-lazygit
./verify.sh

# Repeat with optimised Python (no assert statements can be stripped)
PYTHONOPTIMIZE=1 ./verify.sh

# Optional external privacy denylist (never stored in the repository)
L4_PRIVACY_DENYLIST="private-term" ./verify.sh
L4_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh

# Generic aliases are also accepted
DENYLIST="private-term" ./verify.sh
```

脚本需要 `bash`、`python3` 3.11 或更新版本（用于 `tomllib`）、`luac` 以及 `ruby`（用于真实 YAML 解析与类型校验）。可选工具与手动检查缺失时会输出明确的 `SKIP` 行：

- `ruby` 对 `lazygit/config.yml` 做真实 YAML 解析，并校验字段类型与合法范围。
- `lazygit -c` 只打印默认配置，无法校验自定义文件（缺失或损坏的 YAML 仍可能 exit 0），因此完整交互式 TUI 启动检查明确标为手动 `SKIP`，而不是伪造 `PASS`。
- 可用 `nvim` 时运行 headless `rex-navigation.lua` 测试；它在隔离环境加载 `config.keymaps`，通过 `maparg` 断言 `<C-h>/<C-j>/<C-k>/<C-l>` 四个映射实际存在，导航调用再覆盖左右方向。
- `nvim/tests/rex-lazyvim.lua` 保留为手动 `SKIP`：它需要完整安装的 LazyVim 运行时与 `REX_SESSION`；离线临时环境复测时断言打印 passed、`VimLeavePre` 见退出值 0，但进程偶发退出码 1，原因未定且尚无证据归因于 `VimLeavePre` 事件；问题尚未解决，不计为稳定通过。

脚本检查内容：

1. **隐私边界前置：** 扫描所有非 PNG 文本文件的内容与相对路径名，检查绝对用户路径、家目录相对配置路径、私钥块、类 token 密钥、凭据赋值（含短值、含空格或冒号后换行的带引号 JSON 值）、Bearer token、邮箱地址、IPv4 地址，以及外部注入的禁词。还会递归检查所有 JSON 键是否匹配敏感凭据字段名（`password`、`passwd`、`secret`、`token`、`api_key`、`apikey`、`private_key`、`access_key`、`client_secret`、`auth`、`credential` 及相关变体），对应值非空即失败；JSON 解析值也会与外部禁词比对。违规只报告脱敏后的文件序号、行号与类别（如 `text file #N: credential field`）；匹配值、键名、注入词与文件名绝不回显。
2. **文件清单：** 精确的 39 文件布局：26 个 Neovim 文件、1 个 Lazygit 基线、3 个根文档或脚本、9 个配图相关文件。
3. **JSON 与 TOML：** 解析 `lazyvim.json`、`lazy-lock.json`、`.neoconf.json` 与 `stylua.toml`，并确认 45 个锁定插件、18 个 extras、10 个插件 spec、6 个配置模块、19 个 Lua 文件、43 条 VS Code 键位、5 个全局选项覆盖与 4 个已配置的 Rex 方向；删光选项、去掉键位、`extras` 含非字符串元素或非法锁键都会失败，且不回显键名或原始值。真实的 headless `maparg` 断言见第 6 项。
4. **Lua 与 Shell 语法：** 对全部 19 个 Lua 文件运行 `luac -p`，对 `verify.sh` 运行 `bash -n`。
5. **YAML 与 Lazygit：** 用真实 YAML 解析器解析 `lazygit/config.yml`，校验字段类型与合法范围（例如 `gui.sidePanelWidth` 必须为 `0.10`–`0.90` 内的数值、布尔字段必须为布尔值、`gui.colorScheme` / `gui.border` 必须为允许值），确认 5 个顶层键与 `customCommands: []`，并将完整 TUI 启动检查标为 `SKIP`，因为 `lazygit -c` 不能校验该文件。本归档校验对 `gui.border` 刻意采用保守子集（`rounded`、`single`、`double`、`hidden`），排除了上游允许的 `bold`；如需 `bold` 请调整校验器。
6. **Neovim 测试：** 可用 `nvim` 时 headless 运行 `nvim/tests/rex-navigation.lua`；它在隔离 Neovim 中加载 `config.keymaps`，通过 `maparg` 断言 `<C-h>/<C-j>/<C-k>/<C-l>` 四个映射实际存在（导航调用仅覆盖左右方向）。`rex-lazyvim.lua` 保持手动 `SKIP`：离线复测见 `VimLeavePre` 退出值 0，但进程偶发退出码 1，原因未定且尚无证据归因于 `VimLeavePre` 事件。
7. **全英文检查：** 代码、配置、脚本、`README.md` 与 `assets/README.md` 中拒绝中文字符；只有 `README-zh.md` 可以包含中文。
8. **PNG 配图：** 精确 8 个文件，均为 `1080 × 1440`，chunk CRC 有效，无 `tEXt` / `iTXt` / `zTXt` 元数据块，`IEND` 严格结束，之后没有任何追加字节或额外合法块。
9. **README 引用：** `README.md` 引用 4 张英文 PNG，`README-zh.md` 引用 4 张中文 PNG，`assets/README.md` 列出全部 8 张，且所有相对链接均可解析。

## 6. 隐私、归属与范围

本归档不包含凭据、API key、token、私钥、绝对用户路径、私有仓库名、内部主机名、IP 地址、个人邮箱或个人账号名。8 张 PNG 也不含文本元数据块。验证时的隐私扫描同时检查文件内容与相对文件名。项目特定的禁词可以在验证时通过 `L4_PRIVACY_DENYLIST` / `L4_PRIVACY_DENYLIST_FILE` 或 `DENYLIST` / `DENYLIST_FILE` 注入；注入词不会存入仓库。

与实际配置相比的脱敏与归档改动：

- **Neovim 入口：** 实际 `init.lua` 写死 Homebrew 的 `im-select` 路径；归档版本从 `PATH` 查找 `im-select`，未安装时跳过自动命令，并使用 `vim.system(...):wait(200)` 切回 ABC 输入法。它仍是个人自动化，不是通用输入法要求。
- **Lua 语言服务器：** 实际 `lua_ls` 注释库指向本地 Hammerspoon Spoon 路径；归档的 `library` 列表为空，并保留中性注释。
- **注释：** `keymaps.lua`、`java.lua` 与 `vscode_keymaps.lua` 中的中文注释已翻译为英文，键位行为不变。
- **测试布局：** `tests/rex-navigation.lua` 使用归档路径 `nvim/lua/?.lua`，加载 `config.keymaps` 以断言全部四个 `maparg` 映射，导航调用只覆盖左右方向；其中的 `/test/rex/bin` 是合成 mock 数据，不是真实安装路径。`tests/rex-lazyvim.lua` 保持手动，并存在未解决的偶发 exit 1（原因未定，尚无证据归因于 `VimLeavePre` 事件）。
- **Lazygit：** 实际配置为空，因此只记录原生默认值；运行状态与 PR 缓存不包含在内。
- **省略的运行文件：** `.DS_Store`、已下载插件、插件数据、缓存与会话状态均不包含。
- **保留的上游 starter 文件：** [`nvim/README.md`](nvim/README.md) 与 [`nvim/LICENSE`](nvim/LICENSE) 保留自 LazyVim starter，以维持归属声明。

### 上游归属与本地改动

- **LazyVim starter 与 LazyVim：** `nvim/` 的目录布局和 [`nvim/lua/config/lazy.lua`](nvim/lua/config/lazy.lua) 的引导方式来自 LazyVim starter 模板与 Folke Lemaitre 及贡献者维护的 LazyVim。starter 的 Apache-2.0 许可证保留在 [`nvim/LICENSE`](nvim/LICENSE)。本地改动增加了个人 LazyVim 覆盖、插件 spec、Glow 预览开关、Rex 边缘导航、VS Code 键位分支与 headless 测试；归档改动把注释翻译为英文并移除本地路径。
- **lazy.nvim：** 引导片段沿用 `folke/lazy.nvim` 模式；`lazy-lock.json` 记录实际配置使用的上游插件与 commit 锁定。
- **Lazygit：** `lazygit/config.yml` 与文档中的键名指向 Jesse Duffield 及贡献者维护的 Lazygit（MIT）。基线只包含原生默认值，没有加入自定义主题、自定义命令或个人仓库列表。
- **文档中出现的其他工具名：** Neovim、Glow、`im-select`、Mason、Treesitter、blink.cmp、blink-copilot、copilot.lua、conform.nvim、nvim-jdtls、nvim-lspconfig、lua_ls、mini.icons、nvim-lint、vim-tmux-navigator、Rex、Hammerspoon、VS Code、Git、Lua、Python、JSON、TOML 与 YAML 仅作为名称引用。本归档与这些项目没有关联或背书关系。

## 文件布局

```text
L4-neovim-lazygit/
├── README.md                          # 英文主说明
├── README-zh.md                       # 中文对照说明
├── verify.sh                          # 隐私优先的验证脚本
├── assets/
│   ├── README.md                      # 8 张配图说明
│   ├── 01-cover.png                   # 总览（中文）
│   ├── 01-cover-en.png                # 总览（英文）
│   ├── 02-neovim.png                  # Neovim / LazyVim 结构（中文）
│   ├── 02-neovim-en.png               # Neovim / LazyVim 结构（英文）
│   ├── 03-lazygit.png                 # Lazygit 基线与键位（中文）
│   ├── 03-lazygit-en.png              # Lazygit 基线与键位（英文）
│   ├── 04-workflow.png                # 工作流与层级衔接（中文）
│   └── 04-workflow-en.png             # 工作流与层级衔接（英文）
├── lazygit/
│   └── config.yml                     # 与原生默认值一致的脱敏基线
└── nvim/
    ├── init.lua                       # 入口、剪贴板与输入法自动命令
    ├── lazyvim.json                   # 18 个 LazyVim extras
    ├── lazy-lock.json                 # 45 个锁定插件
    ├── stylua.toml                    # Lua 格式化设置
    ├── .neoconf.json                  # Lua 语言服务器设置
    ├── LICENSE                        # 保留的 LazyVim starter Apache-2.0 许可证
    ├── README.md                      # 保留的 LazyVim starter 说明
    ├── .gitignore                     # 保留的 starter 忽略规则
    ├── lua/
    │   ├── config/
    │   │   ├── autocmds.lua           # 空占位
    │   │   ├── keymaps.lua            # Glow 预览开关与 Rex 衔接
    │   │   ├── lazy.lua               # lazy.nvim 引导与 LazyVim 导入
    │   │   ├── options.lua            # 5 个 LazyVim 全局覆盖
    │   │   ├── rex_navigation.lua     # Rex 内 Ctrl+H/J/K/L 边缘导航
    │   │   └── vscode_keymaps.lua     # 43 条 VS Code 分支键位
    │   └── plugins/                   # 10 个插件 spec（9 启用 + 1 禁用）
    └── tests/
        ├── rex-lazyvim.lua            # 完整 LazyVim 启动测试（手动；退出码异常待排查）
        └── rex-navigation.lua         # mock 的边缘导航测试（verify.sh）
```

[MIT license](../LICENSE)

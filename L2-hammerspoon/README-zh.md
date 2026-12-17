# L2 · 桌面控制中枢（Hammerspoon）

[English](README.md) | [中文](README-zh.md)

[← Part 0 · 七层全景图](../README.md)

![Hammerspoon：确定性的桌面控制中枢](assets/01-cover.png)

L2 是前 AI 时代沉淀下来的确定性执行层。早在 AI Agent 进入工作流之前，这套 Hammerspoon 配置就已经在日常使用：Karabiner 只判断按下了哪个触发键，Hammerspoon 决定这个键具体执行什么——计算窗口几何、把窗口移到另一块屏、聚焦应用、切换输入法，或者守住一条安全边界。它就是一个朴素、稳定、可测试的桌面控制中枢。

分层边界是刻意设计的。L1 负责触发键，通过 URL Scheme 调用 L2；L2 负责执行、窗口计算、多屏策略、应用路由、输入法切换，以及围绕这些行为的离线 Lua 单元测试。两边不重复定义彼此的职责。

## 设计原则：Karabiner 管触发，Hammerspoon 管执行

- **触发键定义在 Karabiner。** `Tab + W` 窗口子层、应用启动键与输入法切换键都在 L1，只负责发送 `hammerspoon://window?action=...`、`hammerspoon://app?name=...`、`hammerspoon://switch-to-english` 或 `hammerspoon://switch-to-chinese`。
- **动作执行归 Hammerspoon。** `window.lua` 计算窗口矩形与目标显示器；`input_source.lua` 执行输入法策略；`utils.lua` 与各功能模块提供其余 URL 事件。
- **每个模块都保持小而立即可测。** 纯 Lua 测试通过 mock 替换 Hammerspoon 运行时（`hs.screen`、`hs.window`、`hs.task`、`hs.timer`、`hs.canvas`、`hs.axuielement`），不需要启动 Hammerspoon 应用。

| 角色 | 职责 | 位置 |
| --- | --- | --- |
| Karabiner-Elements + TypeScript DSL（L1） | 触发键、`Tab + W` 窗口子层、输入法触发 | L1 归档；只保留调用契约 |
| Hammerspoon（L2） | URL 事件分发、窗口引擎、应用与输入法路由、工程校验 | [`hammerspoon/`](hammerspoon/) |
| Lua 单元测试（L2） | 基于 Hammerspoon API mock 的离线行为测试 | [`tests/`](tests/) |
| 校验脚本（L2） | Lua 语法与单测、PNG 检查、README 引用、隐私扫描 | [`verify.sh`](verify.sh) |

## URL Scheme 入口契约

L2 共注册 **16 个 URL 事件**，其中 `window` 事件提供 **23 个窗口动作**。契约稳定且保持精简：

| 事件 | 参数 | 所属模块 | 行为 |
| --- | --- | --- | --- |
| `window` | `action=<action>` | `window.lua` | 执行 23 个窗口动作之一，并把鼠标移回焦点窗口中心 |
| `app` | `name=<application>` | `window.lua` | 打开或聚焦应用，居中鼠标，再应用输入法策略 |
| `reload` | — | `window.lua` | 重载 Hammerspoon 配置 |
| `switch-to-english` | — | `utils.lua` → `input_source.lua` | 通过刷新握手切换到英文输入法 |
| `switch-to-chinese` | — | `utils.lua` → `input_source.lua` | 通过刷新握手切换到中文输入法 |
| `toggle-dock` | — | `utils.lua` → `dock.lua` | 切换左侧 Dock 自动隐藏并调整窗口布局 |
| `copy-bundle-id` | — | `utils.lua` | 复制前台应用 Bundle ID 到剪贴板 |
| `copy-app-name` | — | `utils.lua` | 复制前台应用名称到剪贴板 |
| `toggle-lid-sleep` | — | `utils.lua` | 同时切换屏幕与系统防休眠断言 |
| `toggle-show-keypress` | — | `utils.lua` | 切换实时按键显示 Canvas |
| `show-app-shortcuts` | — | `app_shortcuts.lua` | 打开前台应用的菜单快捷键选择器 |
| `toggle-cheatsheet` | — | `cheatsheet.lua` | 打开或关闭可搜索的快捷键速查面板 |
| `move-lark-windows` | — | `lark.lua` | 把 Lark 会议浮动窗口移到下一块显示器 |
| `clean-keyboard` | — | `keyboard_cleaner.lua` | 锁定键盘，切换 Karabiner 到 Clean，并暂退 Mouseless |
| `profile-sync` | — | `watchers.lua` | 运行同步目录中的 `sync.sh` |
| `profile-pull` | — | `watchers.lua` | 运行同步目录中的 `pull.sh` |

`window` 的 23 个动作是：`left-half`、`right-half`、`top-half`、`bottom-half`、`top-left`、`top-right`、`bottom-left`、`bottom-right`、`maximize`、`center`、`restore`、`wider`、`narrower`、`taller`、`shorter`、`side-toggle`、`next-display`、`previous-display`、`display-1`、`display-2`、`display-3`、`toggle-fullscreen`、`close`。

![模块化架构与 URL Scheme 入口契约](assets/02-architecture.png)

## L2 包含什么

L2 包含 **14 个 Lua 模块**、1 个 Shell 辅助脚本和 2 个快捷键数据文件：

| 模块 | 职责 |
| --- | --- |
| [`hammerspoon/init.lua`](hammerspoon/init.lua) | 入口：关闭窗口动画、启用 `hs.ipc`、监听 Lua 文件自动重载、加载所有模块，并在 `SpoonInstall` 可用时安装 Spoon（缺失时安全跳过） |
| [`hammerspoon/window.lua`](hammerspoon/window.lua) | 窗口几何引擎、23 个动作、多屏路由、鼠标居中与 URL 绑定 |
| [`hammerspoon/input_source.lua`](hammerspoon/input_source.lua) | 英文/中文切换与刷新握手，以及按应用保留或切换输入法的策略 |
| [`hammerspoon/utils.lua`](hammerspoon/utils.lua) | 剪贴板辅助、按键显示浮层、防休眠开关与共享 URL 绑定 |
| [`hammerspoon/cheatsheet.lua`](hammerspoon/cheatsheet.lua) | 可搜索快捷键选择器。从 `configdir/sources/` 读取可选数据（`karabiner.json`、`rex-guide.md`、`neovim-keymaps.lua`），并保留内置 macOS、Karabiner、Vimium、Neovim 与应用快捷键 |
| [`hammerspoon/app_shortcuts.lua`](hammerspoon/app_shortcuts.lua) | 前台应用菜单快捷键选择器，支持 AppleScript 回退及 `configdir/shortcuts/` 下的可选 JSON/CSV 数据 |
| [`hammerspoon/dock.lua`](hammerspoon/dock.lua) | Dock 显隐时的布局协调：每块屏保留相同左侧空间、保护最大化窗口，不保存窗口布局 |
| [`hammerspoon/keyboard_cleaner.lua`](hammerspoon/keyboard_cleaner.lua) | 键盘清洁锁定模式：三键解锁、Karabiner Clean/Default 恢复、Mouseless 暂退与重开 |
| [`hammerspoon/lark.lua`](hammerspoon/lark.lua) | 把 Lark 会议浮动窗口移到下一块显示器 |
| [`hammerspoon/orca_bots.lua`](hammerspoon/orca_bots.lua) | 仅在 Orca 前台时启用 `Command+1`–`9` 切换 Bot，支持 AXPress 与受保护的指针点击回退 |
| [`hammerspoon/watchers.lua`](hammerspoon/watchers.lua) | 显示器与低电量监听，以及异步配置同步脚本（`HAMMERSPOON_SYNC_DIR`，默认 `configdir/sync`），支持合并触发与超时清理 |
| [`hammerspoon/quota_menubar.lua`](hammerspoon/quota_menubar.lua) | 菜单栏额度摘要、过期数据处理、定时刷新与公开额度链接 |
| [`hammerspoon/quota_rex.lua`](hammerspoon/quota_rex.lua) | 通过本机与远端 Rex 路由串行执行额度 CLI 探测的协程驱动 |
| [`hammerspoon/quota_tui.lua`](hammerspoon/quota_tui.lua) | 额度 CLI 终端输出的纯解析器与状态守卫 |
| [`hammerspoon/quota_shell.sh`](hammerspoon/quota_shell.sh) | 额度探测窗格使用的过期令牌 Shell 包装脚本 |
| [`hammerspoon/shortcuts/chrome.json`](hammerspoon/shortcuts/chrome.json) | `app_shortcuts.lua` 使用的通用 Chrome 快捷键目录 |
| [`hammerspoon/shortcuts/obsidian.json`](hammerspoon/shortcuts/obsidian.json) | `app_shortcuts.lua` 使用的通用 Obsidian 快捷键目录 |

### 1. 窗口计算引擎与多屏策略

`window.lua` 的所有动作都从焦点窗口的 `frame()` 与显示器的可用 `frame()` 计算，而不是使用完整屏幕矩形，因此居中和侧边布局不会被菜单栏或 Dock 遮挡。关键行为：

- **半屏与三分之一循环。** `left-half`、`right-half`、`top-half`、`bottom-half` 连续触发时在可用区域的 `1/2` 与 `1/3` 之间循环；从一侧切到另一侧或切换方向时回到 `1/2`。
- **四角、居中、还原与缩放。** 四角动作把可用区域按半切分；`center` 基于可用工作区居中；`restore` 把窗口还原为可用区域的 `60% × 60%` 并居中；`wider` / `narrower` / `taller` / `shorter` 以 5% 步长从右下边缘缩放，并限制在可见屏幕边界内。
- **侧边布局。** `side-toggle` 在横屏按左 → 中 → 右循环，在竖屏按上 → 中 → 下循环。
- **物理显示器顺序。** `sortedScreens()` 按 `fullFrame` 的 `x`、`y`、`id` 排序；`next-display` / `previous-display` 在该顺序上循环；`display-1` / `display-2` / `display-3` 直接跳转，并安全忽略越界或同屏目标。
- **目标屏最大化。** 跨屏移动先调用 `moveToScreen()`，再设置目标屏可用矩形；每次成功动作都会把鼠标移回焦点窗口中心。

![窗口计算引擎与多屏策略](assets/03-window-engine.png)

### 2. 输入法、应用路由与快捷面板

- **输入法策略。** `input_source.lua` 使用 `com.apple.keylayout.ABC` 作为英文输入法、`com.tencent.inputmethod.wetype.pinyin` 作为中文输入法。切换时先切到另一输入法再切回，迫使 macOS 重新绑定输入上下文，并发送无害的右 Control 状态事件刷新前台应用。`KEEP_INPUT_SOURCE_BUNDLE_IDS` 中的聊天应用保留当前输入法；其他应用在 `app` 聚焦后切换为英文。
- **快捷键速查。** `cheatsheet.lua` 把内置快捷键与可选本地数据合并成可搜索面板，支持 Karabiner JSON 结构、`## 日常键位` 下的两列 Markdown 表格以及 Neovim `keymap()` 行；可直接执行窗口、应用、URL、退出、文件夹、按键与 Hammerspoon URL 动作。
- **按应用快捷键面板。** `app_shortcuts.lua` 通过辅助功能读取菜单树，失败时回退 AppleScript；为 Chrome 与 Obsidian 插入 JSON 快捷键集，并支持 `configdir/shortcuts/dbeaver_keys.csv`。
- **Dock 协调。** `dock.lua` 在切换期间只记录最大化窗口的身份，不保存窗口布局；它测量 Dock 占用宽度、等待工作区稳定、安全调整窗口，并跳过非标准、隐藏、最小化与全屏窗口。
- **键盘清洁模式。** `keyboard_cleaner.lua` 把 Karabiner 切到 Clean、优雅退出 Mouseless、吞掉键盘/修饰键/媒体键事件，并用 `Esc + Space + Return` 解锁；恢复意图会持久化，直到 Default 配置恢复与 Mouseless 重开成功。
- **Orca Bot 路由。** `orca_bots.lua` 仅在 Orca 前台时启用 `Command+1`–`9`，通过 AXPress 或受保护的指针点击选中第 N 个可见 Bot 行。
- **系统监听。** `watchers.lua` 监听显示器数量与低电量，并从 `HAMMERSPOON_SYNC_DIR`（默认 `configdir/sync`）运行可执行的 `sync.sh` / `pull.sh`，支持合并后续运行与超时清理。
- **额度面板。** `quota_menubar.lua`、`quota_rex.lua`、`quota_tui.lua` 与 `quota_shell.sh` 在隔离的 Rex 窗格中解析额度 CLI 输出，保护探测生命周期，显示菜单栏摘要，并提供公开的额度查询链接。

### 3. Lua 单元测试与工程化校验

归档包含 **6 个 Lua 测试文件**，全部使用 mock 的 Hammerspoon 运行时；测试只需系统 `lua` 即可运行，不依赖 Hammerspoon 应用，也不依赖任何私有路径：

| 测试文件 | 用例数 | 覆盖范围 |
| --- | --- | --- |
| [`tests/test_window.lua`](tests/test_window.lua) | 7 个命名用例 | 半屏/三分之一循环、竖屏侧边切换、可用工作区居中、物理显示器排序、直接跳屏、Lark 浮窗循环、按键浮层定位 |
| [`tests/test_dock.lua`](tests/test_dock.lua) | 23 个命名用例 | 多屏 Dock 显隐边距、负坐标显示器、拔屏迁移、重复通知、宽度变化、AX 回退、错误隔离、定时器 |
| [`tests/test_cheatsheet.lua`](tests/test_cheatsheet.lua) | 9 个命名用例 | 数据源解析、转义竖线、搜索别名、旧条目排除、缺失数据源、动作分发 |
| [`tests/test_orca_bots.lua`](tests/test_orca_bots.lua) | 12 个命名用例 | 前台门控、行重排、AXPress、指针回退、过期回调、命中测试、异常恢复 |
| [`tests/test_task_lifecycle.lua`](tests/test_task_lifecycle.lua) | 8 个命名用例 | 监听/任务合并、同步目录环境变量处理、超时清理、重载安全、清洁模式恢复、Orca 热键生命周期 |
| [`tests/test_quota_menubar.lua`](tests/test_quota_menubar.lua) | 1 个端到端场景 | TUI 状态守卫、串行额度探测、过期回退、退出围栏、定时器、重载清理 |

合计 **59 个命名用例 + 1 个端到端场景 = 60 项校验全部通过**。`verify.sh` 会执行所有模块与测试的 `luac -p` 语法检查、运行全部 6 个测试文件、校验 8 张 PNG（尺寸、分块 CRC、无文本元数据）、解析 README 配图引用，并运行支持外部禁词注入的通用隐私扫描。

![Lua 单元测试与工程化校验闭环](assets/04-lua-testing.png)

## 隐私与范围

归档自包含，不包含凭据、API Key、Token、私钥、绝对用户路径、私有仓库名、内部主机名或个人邮箱。默认隐私扫描检查绝对用户主目录路径、主目录相对配置/代码路径、私钥块、令牌类密钥、邮箱地址与 IPv4 地址。项目专用禁词可在校验时通过 `L2_PRIVACY_DENYLIST` 或 `L2_PRIVACY_DENYLIST_FILE` 外部注入，注入词不会存入仓库。

额度模块使用通用账号别名（`A1`、`B1`、`G1`）和通用 `Remote Host` 标签，不包含个人账号或主机标签；配置同步监听使用可配置目录，不写死个人路径；速查面板只读取 `configdir/sources/` 下的可选数据源，不加载可执行配置。

代码中保留的真实应用与布局名称清单如下，便于核对：

- **输入法策略：** 微信输入法（`com.tencent.inputmethod.wetype.pinyin`）作为中文输入法；微信、Lark、QQ 的 Bundle ID 作为保留当前输入法的聊天应用。
- **功能集成：** Lark 会议（`Lark Meetings`）、Orca（`com.stablyai.orca`）、Karabiner-Elements CLI 与 Mouseless（`net.sonuscape.mouseless`）。
- **快捷键目录与内置速查：** Chrome 与 Obsidian JSON 快捷键集；内置的 Neovim、Vimium、Typeless、Maccy、微信输入法、Karabiner、Mouseless 与 macOS 条目。
- **窗口测试数据：** 仅作为合成几何数据的显示器矩形（`1728 × 1117`、`2560 × 1440` 与竖屏 `1440 × 2560`），不对应设备标识。

## 快速开始与校验

把 [`hammerspoon/`](hammerspoon/) 中的内容复制到 Hammerspoon 配置目录（即 `hs.configdir`）后重载 Hammerspoon。加载时，`init.lua` 会关闭窗口动画、启用 `hs.ipc`、启动 Lua 文件监听、加载全部模块，并通过 `utils.init()` 默认开启屏幕与系统防休眠。Spoon 安装采用尽力而为策略：缺少 `SpoonInstall` 时启动继续并记录跳过日志。可选快捷键数据源放在 `configdir/sources/`，可选 JSON/CSV 快捷键集放在 `configdir/shortcuts/`，可选配置同步脚本放在 `configdir/sync/` 或 `HAMMERSPOON_SYNC_DIR` 指定的目录。

在本目录运行测试与完整归档校验：

```bash
cd L2-hammerspoon
lua tests/test_window.lua
./verify.sh

# 可选：外部注入隐私禁词
L2_PRIVACY_DENYLIST="private-term" ./verify.sh
L2_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh
```

`verify.sh` 需要 `lua`、`luac`、`bash` 与 `python3`。它用英文输出 `PASS` / `FAIL`，任一 Lua 语法检查、测试用例、PNG 检查、README 引用检查或隐私检查失败都会以非零状态退出。

## 文件结构

```text
L2-hammerspoon/
├── README.md                          # 英文主说明
├── README-zh.md                       # 中文说明
├── verify.sh                          # Lua / PNG / README / 隐私校验
├── assets/
│   ├── README.md                      # 8 张配图说明
│   ├── 01-cover.png                   # 封面（中文）
│   ├── 01-cover-en.png                # 封面（英文）
│   ├── 02-architecture.png            # 模块化架构与 URL Scheme（中文）
│   ├── 02-architecture-en.png         # 模块化架构与 URL Scheme（英文）
│   ├── 03-window-engine.png           # 窗口计算引擎与多屏策略（中文）
│   ├── 03-window-engine-en.png        # 窗口计算引擎与多屏策略（英文）
│   ├── 04-lua-testing.png             # Lua 单测与工程校验闭环（中文）
│   └── 04-lua-testing-en.png          # Lua 单测与工程校验闭环（英文）
├── hammerspoon/
│   ├── init.lua                       # 入口与模块加载
│   ├── window.lua                     # 窗口几何引擎与 URL 分发
│   ├── input_source.lua               # 输入法切换与按应用策略
│   ├── utils.lua                      # 剪贴板、按键浮层、防休眠辅助
│   ├── cheatsheet.lua                 # 可搜索快捷键速查
│   ├── app_shortcuts.lua              # 前台应用快捷键选择器
│   ├── dock.lua                       # Dock 布局协调
│   ├── keyboard_cleaner.lua           # 键盘锁定与恢复
│   ├── lark.lua                       # Lark 会议窗口辅助
│   ├── orca_bots.lua                  # Orca Bot 快捷键路由
│   ├── watchers.lua                   # 显示器、电量与配置同步监听
│   ├── quota_menubar.lua              # 额度菜单栏摘要
│   ├── quota_rex.lua                  # 额度探测协程驱动
│   ├── quota_tui.lua                  # 额度 TUI 解析与守卫
│   ├── quota_shell.sh                 # 过期令牌 Shell 包装脚本
│   └── shortcuts/
│       ├── chrome.json                # 通用 Chrome 快捷键集
│       └── obsidian.json              # 通用 Obsidian 快捷键集
└── tests/
    ├── test_cheatsheet.lua            # 速查数据源与动作测试
    ├── test_dock.lua                  # Dock 切换测试
    ├── test_orca_bots.lua             # Orca Bot 路由测试
    ├── test_quota_menubar.lua         # 额度端到端场景
    ├── test_task_lifecycle.lua        # 监听、清洁模式与热键生命周期测试
    └── test_window.lua                # 窗口几何与多屏测试
```

[MIT 许可证](../LICENSE)

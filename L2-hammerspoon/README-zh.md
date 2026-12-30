# L2 · Hammerspoon 桌面控制中枢

[English](README.md) | [中文](README-zh.md)

[← Part 0 · 七层全景图](../README.md)

L2 把 **窗口切换、快捷键查找和顺手小工具** 放在一起。L1 的 Karabiner 负责识别触发键，Hammerspoon 负责把窗口挪到目标屏幕、找回忘了的快捷键，或在擦键盘前锁住按键。

**配图顺序** · 01 总览 → 02 快捷键查找 → 03 窗口引擎 → 04 小工具集合

![Hammerspoon 桌面控制中枢的三张卡片分别展示窗口切换、快捷键查找和顺手小工具](assets/01-cover.png)

## 快捷键查找

全局快捷键只管一半。比如在 Chrome 里误关了标签页，能把「重新打开」和对应的按键一起查出来，下次就更容易记住。

- **跨应用速查。** 按 `Option + Space`，输入 `Spotlight`，就能看到 `Cmd + Space`，按回车可直接执行。[`cheatsheet.lua`](hammerspoon/cheatsheet.lua) 共 1317 行，把 macOS、Karabiner、Vimium、Neovim 和应用规则与 Rex 等可选本地数据合并检索。带动作的条目能调整窗口、启动或退出应用、打开文件夹或网址、模拟按键和触发 Hammerspoon 事件。
- **查当前应用的键位。** 让 Chrome 保持在前台，按 `Tab + H + K` 触发 `show-app-shortcuts`，搜 `Reopen` 即可找到「重新打开刚关闭的标签页」对应的 `Cmd + Shift + T`。[`app_shortcuts.lua`](hammerspoon/app_shortcuts.lua) 共 807 行，通过辅助功能（AX）实时读取菜单树，必要时回退到 AppleScript。Chrome 和 Obsidian 优先使用随附的 JSON 目录，DBeaver 可选用 `configdir/shortcuts/dbeaver_keys.csv`。

速查面板还会从 `configdir/sources/` 读取可选数据，包括 Karabiner JSON、Rex 指南中 `## 日常键位` 下的两列表格和 Neovim 的 `keymap()` 行。

![全局速查面板查找 Spotlight，前台应用选择器显示 Chrome 重新打开标签页的快捷键](assets/02-shortcuts.png)

## 窗口切换与多屏布局

L2 支持 **23 个窗口动作**。L1 将其中 22 个映射到 `Tab + W` 子层，另用 `Cmd + Shift + W` 单独触发 `close`。按住 `Tab + W`，按 `H` 将窗口放到左半屏，再按一次改为左侧三分之一。用 `I`、`O`、`P` 可以按物理顺序跳到前三块屏幕。[`window.lua`](hammerspoon/window.lua) 按可用工作区计算布局，执行动作后把鼠标移回焦点窗口中心。

![窗口分区、显示器物理排序与 Dock 留边策略](assets/03-window-engine.png)

- **半屏与三分之一循环。** `left-half`、`right-half`、`top-half`、`bottom-half` 连续触发时在可用区域的 `1/2` 与 `1/3` 之间循环；从一侧切到另一侧或切换方向时回到 `1/2`。
- **四角、居中、还原与缩放。** 四角动作把可用区域按半切分；`center` 基于可用工作区居中；`restore` 把窗口还原为可用区域的 `60% × 60%` 并居中；`wider` / `narrower` / `taller` / `shorter` 以 5% 步长从右下边缘缩放，并限制在可见屏幕边界内。
- **侧边布局。** `side-toggle` 在横屏按左 → 中 → 右循环，在竖屏按上 → 中 → 下循环。
- **物理显示器顺序。** `sortedScreens()` 按 `fullFrame` 的 `x`、`y`、`id` 排序；`next-display` / `previous-display` 在该顺序上循环；`display-1` / `display-2` / `display-3` 直接跳转，并安全忽略越界或同屏目标。
- **目标屏最大化。** 跨屏移动先调用 `moveToScreen()`，再设置目标屏可用矩形；每次成功动作都会把鼠标移回焦点窗口中心。

## 顺手小工具集合

![六个场景涵盖 AI 额度、Orca Bot、输入法、键盘清洁、桌面开关与系统监听](assets/04-utilities.png)

- **AI 额度菜单栏监控。** `quota_*` 模块与 `quota_provider.py` 通过结构化 CLI 与 API 输出查询本机 Codex、本机 AGY 与 OpenCode Go，按账号缓存 AGY 与 OpenCode Go 快照，并在菜单栏标记过期或故障来源。OpenCode Go 通过官方 `/inference/go/v1/usage` 接口展示 5 小时、每周和每月剩余比例，凭据仅在内存中读取自 `OPENCODE_API_KEY` 或临时本地 `opencode serve` 的一次性随机 Basic Auth 密码，不打印、不落盘。远端 AGY 探测默认关闭，仅在启动 Hammerspoon 前显式设置 `QUOTA_REMOTE_HOST` 为 SSH 主机别名时才会启用 `Remote Host` 来源。
- **Orca Bot 快捷切换与快捷操作。** 仅在 Orca 处于前台时，按 `Cmd+1` 到 `Cmd+9` 选择对应的可见 Bot，按 `Cmd+Opt+N` 二次确认后通过 Orca CLI 重开当前 Bot 的 Home 聊天。`Cmd+Ctrl` 快捷键可展开或折叠（收起）Bots 或合并后的 Workspaces/Threads 侧栏分组（`B`、`P`、`T`）、展开或折叠（收起）当前 Bot 聊天（`E`）、打开待办 Item（`O`）、直达 Bot 明细首页（`H`）或打开 Bot 设置（`,`）。`Cmd+Ctrl+O` 跨页优先打开未暂停的 **Needs you** 条目，在最高优先级分组内优先选 Home 会话，再按列表顺序选择。选择与导航会校验焦点，在 Item 详情与主聊天输入框之间跟随焦点，适配合并及扁平侧栏结构，限制 AX 扫描耗时，并在进程退出后清理临时输出。其他应用保留自己的快捷键。
- **按应用自动切输入法。** 通过 L2 聚焦应用时，微信、Lark 和 QQ 保留当前输入法，其他应用切到英文。
- **键盘清洁锁定模式。** 按 `Tab + H + C` 触发 `clean-keyboard` 后即可擦拭键盘。同时按 `Esc + Space + Return` 解锁，恢复 Karabiner 的 Default 配置并重新打开 Mouseless。
- **实用桌面小开关。** 切换防休眠、显示实时按键浮层，或复制前台应用的名称和 Bundle ID。
- **显示、电量与同步监听。** `watchers.lua` 负责屏幕插拔提醒、低电量通知和配置同步。`dock.lua` 给 Dock 留边，`lark.lua` 把会议浮窗移到下一屏。

## Karabiner 如何触发 Hammerspoon

- **触发键定义在 Karabiner。** `Tab + W` 窗口子层、应用启动键与输入法切换键都在 L1，只负责发送 `hammerspoon://window?action=...`、`hammerspoon://app?name=...`、`hammerspoon://switch-to-english` 或 `hammerspoon://switch-to-chinese`。
- **动作执行归 Hammerspoon。** `window.lua` 计算窗口矩形与目标显示器；`input_source.lua` 执行输入法策略；`utils.lua` 与各功能模块提供其余 URL 事件。
- **测试离线运行。** Lua 测试模拟 `hs.screen`、`hs.window`、`hs.task`、`hs.timer`、`hs.canvas` 和 `hs.axuielement` 等 Hammerspoon API；Python 提供器测试只使用本地伪造进程，不调用已安装的 CLI 或 SSH。

| 角色 | 职责 | 位置 |
| --- | --- | --- |
| Karabiner-Elements + TypeScript DSL（L1） | 触发键、`Tab + W` 窗口子层、输入法触发 | L1 归档；只保留调用契约 |
| Hammerspoon（L2） | URL 事件分发、窗口引擎、应用与输入法路由、工程校验 | [`hammerspoon/`](hammerspoon/) |
| Lua 单元测试（L2） | 基于 Hammerspoon API mock 的离线行为测试 | [`tests/`](tests/) |
| 校验脚本（L2） | Lua/Python 语法与测试、PNG 检查、README 引用、隐私扫描 | [`verify.sh`](verify.sh) |

### URL 事件

L2 共注册 **16 个 URL 事件**，其中 `window` 事件提供 **23 个窗口动作**。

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

### 模块与快捷键数据

L2 包含 **14 个 Lua 模块**、1 个 Python 提供器脚本和 2 个快捷键数据文件：

| 模块 | 职责 |
| --- | --- |
| [`hammerspoon/init.lua`](hammerspoon/init.lua) | 入口：关闭窗口动画、启用 `hs.ipc`、监听 Lua 文件自动重载、加载所有模块，并在 `SpoonInstall` 可用时安装 Spoon（缺失时安全跳过） |
| [`hammerspoon/window.lua`](hammerspoon/window.lua) | 窗口几何引擎、23 个动作、多屏路由、鼠标居中与 URL 绑定 |
| [`hammerspoon/input_source.lua`](hammerspoon/input_source.lua) | 按应用保留输入法（`KEEP_INPUT_SOURCE_BUNDLE_IDS`）或切换 ABC（`com.apple.keylayout.ABC`）与微信输入法，用右 Control 键状态事件刷新输入上下文 |
| [`hammerspoon/utils.lua`](hammerspoon/utils.lua) | 剪贴板辅助、按键显示浮层、防休眠开关与共享 URL 绑定 |
| [`hammerspoon/cheatsheet.lua`](hammerspoon/cheatsheet.lua) | 可搜索快捷键选择器。从 `configdir/sources/` 读取可选数据（`karabiner.json`、`rex-guide.md`、`neovim-keymaps.lua`），并保留内置 macOS、Karabiner、Vimium、Neovim、Orca 与应用快捷键；Orca 动作带前台应用守卫 |
| [`hammerspoon/app_shortcuts.lua`](hammerspoon/app_shortcuts.lua) | 前台应用菜单快捷键选择器，支持 AppleScript 回退及 `configdir/shortcuts/` 下的可选 JSON/CSV 数据 |
| [`hammerspoon/dock.lua`](hammerspoon/dock.lua) | 每块屏保留相同的左边距，Dock 显隐时只记录最大化窗口的标识，跳过非标准、隐藏、最小化和全屏窗口，不保存窗口布局 |
| [`hammerspoon/keyboard_cleaner.lua`](hammerspoon/keyboard_cleaner.lua) | 三键解锁前拦截普通键、修饰键和媒体键，保留恢复标记直到 Karabiner 的 Default 配置和 Mouseless 恢复 |
| [`hammerspoon/lark.lua`](hammerspoon/lark.lua) | 把 Lark 会议浮动窗口移到下一块显示器 |
| [`hammerspoon/orca_bots.lua`](hammerspoon/orca_bots.lua) | 仅在 Orca 前台时启用 `Command+1`–`9` 切换 Bot 与 `Cmd+Opt+N` 二次确认重开新聊天，支持 AXPress 与受保护的指针点击回退、Maccy 面板屏蔽、受限 Bot 列表扫描及 Item/聊天焦点确认 |
| [`hammerspoon/orca_keys.lua`](hammerspoon/orca_keys.lua) | 注册 `Cmd+Ctrl` 侧栏展开/折叠、聊天展开/折叠、Item、Home 与设置快捷键，解析合并及扁平侧栏外壳，在截止时间约束下聚焦 Item 详情与主聊天输入框，并通过 Orca CLI 查询 Item，支持错误脱敏与临时文件清理 |
| [`hammerspoon/watchers.lua`](hammerspoon/watchers.lua) | 显示器与低电量监听，以及异步配置同步脚本（`HAMMERSPOON_SYNC_DIR`，默认 `configdir/sync`），支持合并触发与超时清理 |
| [`hammerspoon/quota_menubar.lua`](hammerspoon/quota_menubar.lua) | 菜单栏额度摘要，固定 AGY 账号槽位、按账号缓存快照、OpenCode Go 5 小时/每周/每月摘要与缓存、仅汇总 AGY 的 Gemini 分组并据此提醒、按需启用远端探测、失败退避、过期数据处理、定时刷新与公开额度链接 |
| [`hammerspoon/quota_tasks.lua`](hammerspoon/quota_tasks.lua) | `quota_provider.py` 的 `hs.task` 运行器，管理各来源超时（含 OpenCode Go）、取消与原生回调清理 |
| [`hammerspoon/quota_provider.py`](hammerspoon/quota_provider.py) | 一次性提供器：查询 Codex app-server、本机 AGY JSON 命令与 OpenCode Go 用量 API（凭据仅内存读取，拒绝重定向），仅在设置 `QUOTA_REMOTE_HOST` 时按需通过 SSH 查询远端 AGY，仅输出规范化窗口、通用账号别名和错误码 |
| [`hammerspoon/shortcuts/chrome.json`](hammerspoon/shortcuts/chrome.json) | `app_shortcuts.lua` 使用的通用 Chrome 快捷键目录 |
| [`hammerspoon/shortcuts/obsidian.json`](hammerspoon/shortcuts/obsidian.json) | `app_shortcuts.lua` 使用的通用 Obsidian 快捷键目录 |

## 离线测试与校验

归档包含 **7 个 Lua 测试文件**（使用 mock 的 Hammerspoon 运行时）与 **1 个 Python 提供器测试模块**（24 个离线 `unittest` 用例）。Lua 测试只需系统 `lua`；Python 提供器测试只使用本地伪造进程和临时目录，不调用已安装的 CLI 或 SSH，也不依赖 Hammerspoon 应用或任何私有路径：

| 测试文件 | 用例数 | 覆盖范围 |
| --- | --- | --- |
| [`tests/test_window.lua`](tests/test_window.lua) | 7 个命名用例 | 半屏/三分之一循环、竖屏侧边切换、可用工作区居中、物理显示器排序、直接跳屏、Lark 浮窗循环、按键浮层定位 |
| [`tests/test_dock.lua`](tests/test_dock.lua) | 23 个命名用例 | 多屏 Dock 显隐边距、负坐标显示器、拔屏迁移、重复通知、宽度变化、AX 回退、错误隔离、定时器 |
| [`tests/test_cheatsheet.lua`](tests/test_cheatsheet.lua) | 11 个命名用例 | 数据源解析、转义竖线、搜索别名、旧条目排除、缺失数据源、动作分发、Orca 快捷键清单与前台守卫 |
| [`tests/test_orca_bots.lua`](tests/test_orca_bots.lua) | 99 个命名用例 | 前台与 Maccy 面板门控、行重排、AXPress、指针回退、投递前遮挡/失焦与按下失败复核、写前共享截止时间与最终树归属检查、新聊天确认与 CLI 校验、受限 Bot 扫描、跨行脱敏与截止时间、Item/聊天焦点钩子 |
| [`tests/test_orca_keys.lua`](tests/test_orca_keys.lua) | 156 个命名用例 | 共享 Orca 守卫、合并及旧版侧栏分组、Bot 聊天展开/折叠、Item 查找与分页、Bot Home/设置导航、扁平与右侧栏外壳、Item/聊天焦点校验与在导航或手动切换焦点时取消异步聚焦重试、行复用与截止时间写前复核、跨列表/归属 fail-closed 检查、AX 截止时间、CLI 环境隔离、跨行脱敏与进程退出后异步清理临时文件 |
| [`tests/test_task_lifecycle.lua`](tests/test_task_lifecycle.lua) | 8 个命名用例 | 监听/任务合并、同步目录环境变量处理、超时清理、重载安全、清洁模式恢复、Orca 热键生命周期 |
| [`tests/test_quota_menubar.lua`](tests/test_quota_menubar.lua) | 1 个端到端场景 | 固定 AGY 账号槽位、按账号与 OpenCode Go 快照及缓存、仅汇总 AGY 的 Gemini 分组及提醒、OpenCode Go 降级与暂停、失败退避、过期回退、任务超时、重载清理、GC |
| [`tests/test_quota_provider.py`](tests/test_quota_provider.py) | 24 个命名用例 | Codex app-server stdio/RPC、AGY JSON 解析、别名脱敏、按需启用的 SSH 错误、OpenCode Go 解析/schema、本地 Basic Auth、拒绝重定向、脱敏用量错误、未知身份拒绝、小数秒重置时间、进程组回收、取消 |

合计 **304 个命名 Lua 用例 + 1 个端到端 Lua 场景 = 305 项 Lua 校验**，再加 **24 个 Python 提供器用例 = 共 329 项校验全部通过**。`verify.sh` 会执行所有 Lua 模块与测试的 `luac -p` 语法检查、Python 语法检查并运行 Python 提供器测试、运行全部 7 个 Lua 测试文件、校验 8 张 PNG（尺寸、分块 CRC、无文本元数据）、解析 README 配图引用，并运行覆盖 Lua、Python 与文档文件且支持外部禁词注入的通用隐私扫描。

## 隐私与范围

归档自包含，不包含凭据、API Key、Token、私钥、绝对用户路径、私有仓库名、内部主机名或个人邮箱。默认隐私扫描检查绝对用户主目录路径、主目录相对配置/代码路径、私钥块、令牌类密钥、邮箱地址与 IPv4 地址。项目专用禁词可在校验时通过 `L2_PRIVACY_DENYLIST` 或 `L2_PRIVACY_DENYLIST_FILE` 外部注入，注入词不会存入仓库。

额度模块使用通用账号别名（`A1`、`B1`、`G1`）、通用样例句柄（`alpha`、`beta`、`gamma`）和通用 `Remote Host` 标签，不包含个人账号或主机标签；提供器仅输出规范化窗口、别名和错误码。OpenCode Go 凭据仅在内存中读取自 `OPENCODE_API_KEY` 或临时本地服务的一次性密码，不打印、不落盘、不回显到错误中。配置同步监听使用可配置目录，不写死个人路径；速查面板只读取 `configdir/sources/` 下的可选数据源，不加载可执行配置。

代码中保留的真实应用与布局名称清单如下，便于核对：

- **输入法策略：** 微信输入法（`com.tencent.inputmethod.wetype.pinyin`）作为中文输入法；微信、Lark、QQ 的 Bundle ID 作为保留当前输入法的聊天应用。
- **功能集成：** Lark 会议（`Lark Meetings`）、Orca（`com.stablyai.orca`）及其内置 CLI、Maccy（`org.p0deje.Maccy`）、Karabiner-Elements CLI 与 Mouseless（`net.sonuscape.mouseless`）。
- **快捷键目录与内置速查：** Chrome 与 Obsidian JSON 快捷键集；内置的 Neovim、Vimium、Typeless、Maccy、微信输入法、Karabiner、Mouseless 与 macOS 条目。
- **窗口测试数据：** 仅作为合成几何数据的显示器矩形（`1728 × 1117`、`2560 × 1440` 与竖屏 `1440 × 2560`），不对应设备标识。

## 快速开始与校验

把 [`hammerspoon/`](hammerspoon/) 中的内容复制到 Hammerspoon 配置目录（即 `hs.configdir`）后重载 Hammerspoon。加载时，`init.lua` 会关闭窗口动画、启用 `hs.ipc`、启动 Lua 文件监听、加载全部模块，并通过 `utils.init()` 默认开启屏幕与系统防休眠。Spoon 安装采用尽力而为策略：缺少 `SpoonInstall` 时启动继续并记录跳过日志。可选快捷键数据源放在 `configdir/sources/`，可选 JSON/CSV 快捷键集放在 `configdir/shortcuts/`，可选配置同步脚本放在 `configdir/sync/` 或 `HAMMERSPOON_SYNC_DIR` 指定的目录。OpenCode Go 额度探测可通过 `OPENCODE_API_KEY` 或已安装的 `opencode` 可执行文件（`~/.local/bin/opencode` 或 `~/.opencode/bin/opencode`）启用。远端 AGY 额度探测默认关闭；如需启用，请在启动 Hammerspoon 前将 SSH 主机别名写入 `QUOTA_REMOTE_HOST`（例如执行 `launchctl setenv QUOTA_REMOTE_HOST my-ssh-alias`），并使用非交互密钥认证与已核实的主机密钥。`launchctl setenv` 只影响新启动的进程，设置后须完全退出并重新启动 Hammerspoon；仅重载 Lua 配置不会生效。

在本目录运行测试与完整归档校验：

```bash
cd L2-hammerspoon
lua tests/test_window.lua
python3 -B tests/test_quota_provider.py
./verify.sh

# 可选：外部注入隐私禁词
L2_PRIVACY_DENYLIST="private-term" ./verify.sh
L2_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh
```

`verify.sh` 需要 `lua`、`luac`、`bash` 与 `python3`。它用英文输出 `PASS` / `FAIL`，任一 Lua 或 Python 语法检查、Lua 或 Python 测试用例、PNG 检查、README 引用检查或隐私检查失败都会以非零状态退出。

## 文件结构

```text
L2-hammerspoon/
├── README.md                          # 英文主说明
├── README-zh.md                       # 中文说明
├── verify.sh                          # Lua / Python / PNG / README / 隐私校验
├── assets/
│   ├── README.md                      # 8 张配图说明
│   ├── 01-cover.png                   # 封面（中文）
│   ├── 01-cover-en.png                # 封面（英文）
│   ├── 02-shortcuts.png               # 全局与应用快捷键查找（中文）
│   ├── 02-shortcuts-en.png            # 全局与应用快捷键查找（英文）
│   ├── 03-window-engine.png           # 窗口计算引擎与多屏策略（中文）
│   ├── 03-window-engine-en.png        # 窗口计算引擎与多屏策略（英文）
│   ├── 04-utilities.png               # 六组顺手小工具（中文）
│   └── 04-utilities-en.png            # 六组顺手小工具（英文）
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
│   ├── orca_bots.lua                  # Orca Bot 切换、新聊天与焦点钩子
│   ├── orca_keys.lua                  # Orca 侧栏、Item、Home 与设置快捷键
│   ├── watchers.lua                   # 显示器、电量与配置同步监听
│   ├── quota_menubar.lua              # 额度菜单栏摘要与账号缓存
│   ├── quota_tasks.lua                # 额度提供器任务与超时管理
│   ├── quota_provider.py              # 规范化 Codex、AGY 与 OpenCode Go 额度提供器
│   └── shortcuts/
│       ├── chrome.json                # 通用 Chrome 快捷键集
│       └── obsidian.json              # 通用 Obsidian 快捷键集
└── tests/
    ├── test_cheatsheet.lua            # 速查数据源与动作测试
    ├── test_dock.lua                  # Dock 切换测试
    ├── test_orca_bots.lua             # Orca Bot 切换与新聊天测试
    ├── test_orca_keys.lua             # Orca 侧栏、Item 与焦点测试
    ├── test_quota_menubar.lua         # 额度端到端场景
    ├── test_quota_provider.py         # 离线 Codex、AGY 与 OpenCode Go 提供器测试
    ├── test_task_lifecycle.lua        # 监听、清洁模式与热键生命周期测试
    └── test_window.lua                # 窗口几何与多屏测试
```

[MIT 许可证](../LICENSE)

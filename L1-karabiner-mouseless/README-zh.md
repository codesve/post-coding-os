# L1 · 系统改键与零鼠标层（Karabiner TS + Mouseless + Vimium C）

[English](README.md) | [中文](README-zh.md)

[← Part 0 · 七层全景图](../README.md)

![前 AI 时代留下的键盘习惯，我现在还在用](assets/01-cover.png)

这套东西不是 AI 时代的新发明。改键、用 `Tab` 当应用与窗口子层、用 `Space` 当导航与鼠标层，都是前 AI 时代留下来的长期习惯：那时候每天主要还是在写代码，键位来自 Vim、分体键盘和在终端里反复切换窗口。

现在我和 AI 交流主要靠语音，打字频率也比以前低，但每天切换应用、管理窗口、操作终端用的还是同一批快捷键；肌肉记忆比语音输入更早形成。L1 归档的是这部分还在用的老习惯，不是一套为 AI 工作流新造的快捷键。

L1 覆盖五块内容：**Tab 应用切换与窗口管理**、**Space 导航和鼠标层**、**Vimium C 浏览器层**、**Mouseless 逃生舱**、**TypeScript 工程化验证**。

## 设计原则：尽量把自定义快捷键集中在 Karabiner

- **自定义触发键尽量集中在 Karabiner 这一层。** `Tab` 应用切换/窗口管理与 `Space` 导航鼠标层写在同一份 TypeScript 配置里，键位靠 `createVariableKeySubLayers()` 与 `createSimultaneousLayer()` 统一维护。
- **Hammerspoon 只做动作执行层。** Karabiner 通过 `hammerspoon://window?action=...`、`hammerspoon://app?name=...` 调它；窗口计算、移动、多屏策略和测试属于 L2，不在这一层重复定义快捷键。
- **Vimium C 与 Mouseless 只是浏览器与兜底补充。** 浏览器内页用 Vimium C 的键盘导航；遇到 Karabiner 鼠标层覆盖不到的界面或临时需要网格定位时，再用 Mouseless 的屏幕网格兜底。它们不承担全局自定义快捷键。

| 角色 | 负责什么 | 位置 |
| --- | --- | --- |
| Karabiner-Elements + TypeScript DSL | 自定义触发键、Space 层、`Tab + W` 窗口层定义 | [`karabiner/`](karabiner/) |
| Hammerspoon（L2） | 执行窗口等动作，接收 URL scheme | 本目录只保留调用契约，实现留给 L2 |
| Vimium C | 浏览器内的键盘导航与排除规则 | [`vimium-c/settings.json`](vimium-c/settings.json) |
| Mouseless | 屏幕网格与零鼠标逃生舱 | [`mouseless/config.yaml`](mouseless/config.yaml) |

## L1 覆盖内容

### 1. Tab 应用切换与窗口管理

`Tab` 是一个被按住时才切换语义的变量键：**单击仍然是 `Tab`**，按住后再按子层键进入对应操作。本目录的 `karabiner/rules.ts` 包含真实的应用启动层、分组应用子层、网站启动层、退出应用条目、输入法切换触发以及窗口管理子层。应用启动统一走 `hammerspoon://app?name=...`；`quit()` 是本目录新增的 AppleScript 辅助函数。真实应用与网站清单不在本 README 重复列出，见下方隐私与范围说明。

按住 `Tab` 再按 `W`，进入窗口管理子层。Karabiner 只负责定义触发键，实际执行全部交给 Hammerspoon：

| 按键 | 动作 | 调用 |
| --- | --- | --- |
| `Tab + W + H` / `L` | 左半屏 / 右半屏 | `hammerspoon://window?action=left-half` / `right-half` |
| `Tab + W + K` / `J` | 上半屏 / 下半屏 | `top-half` / `bottom-half` |
| `Tab + W + Y` / `U` / `N` / `M` | 左上 / 右上 / 左下 / 右下四角 | `top-left` / `top-right` / `bottom-left` / `bottom-right` |
| `Tab + W + F` | 最大化 | `maximize` |
| `Tab + W + C` | 居中 | `center` |
| `Tab + W + R` | 还原 | `restore` |
| `Tab + W + G` | 全屏切换 | `toggle-fullscreen` |
| `Tab + W + ,` | 切换侧边布局 | `side-toggle` |
| `Tab + W + .` / `/` | 下一个 / 上一个显示器 | `next-display` / `previous-display` |
| `Tab + W + I` / `O` / `P` | 切换到显示器 1 / 2 / 3 | `display-1` / `display-2` / `display-3` |
| `Tab + W + ←` / `→` | 调窄 / 调宽 | `narrower` / `wider` |
| `Tab + W + ↓` / `↑` | 调高 / 调矮 | `taller` / `shorter` |

![Space 导航与鼠标层映射](assets/02-space-layer.png)

### 2. Space 导航与鼠标层

先按住 `Space`，并在 **300ms 阈值**内按下层内键，进入导航鼠标层；按住期间继续用同一层里的键。需要注意：`simultaneous_options.to_after_key_up` 只在 `Space` 与层内键这组组合键**全部松开**时才清零层变量，先松开其中一个键时层变量可能仍保持，直到组合键全部松开。`key_down_order: strict`、`key_up_order: strict_inverse` 和 300ms 阈值一起避免快速打字误触。完整映射在 [`karabiner/rules.ts`](karabiner/rules.ts)：

| 按键 | 动作 | 说明 |
| --- | --- | --- |
| `Space + H` / `J` / `K` / `L` | ← / ↓ / ↑ / → | Vim 式方向键 |
| `Space + S` / `D` / `F` / `G` | 指针左 / 上 / 下 / 右 | Karabiner 原生 `mouse_key`，x/y count 参数绝对值 `768` |
| `Space + V` / `C` | 左键 / 右键 | 原生 `pointing_button` |
| `Space + M` | 滚轮上 | `vertical_wheel` -64 |
| `Space + ,` | 滚轮下 | `vertical_wheel` +64 |
| `Space + .` | 滚轮右 | `horizontal_wheel` -64 |
| `Space + /` | 滚轮左 | `horizontal_wheel` +64 |
| `Space + U` / `P` | 行首 / 行尾 | `Cmd+←` / `Cmd+→` |
| `Space + I` / `O` | 上翻页 / 下翻页 | `Page Up` / `Page Down` |
| `Space + B` / `W` | 按词左移 / 右移 | `Option+←` / `Option+→` |
| `Space + Delete` | 前向删除 | `delete_forward` |

Karabiner `to.mouse_key` 的约定是正值 `horizontal_wheel` 向左滚、负值向右滚：`Space + .` 发送 `horizontal_wheel: -64`，实际向右滚；`Space + /` 发送 `horizontal_wheel: +64`，实际向左滚，与 `rules.ts` 中的实际规则一致。

`768` 是 Karabiner `mouse_key.x` / `mouse_key.y` 的 count 参数，单位不是速度，也不能直接换算成固定像素速度。数值按 Mouseless free mode 默认节奏（`base_move_speed: 5px/tick`）的速度手感选取；实际光标速度还受 macOS 指针跟踪速度与显示缩放影响，按手感调整即可。

![窗口管理与 L1→L2 交接](assets/03-window-handoff.png)

### 3. Vimium C 浏览器层

Vimium C 文件是通用示例：[`vimium-c/settings.json`](vimium-c/settings.json)。它保留 `vimSync: true`、`keyLayout: 2` 与 `searchUrl`，排除规则使用保留的 `.test` 占位域名（`mail.placeholder.test`、`docs.placeholder.test`），搜索 URL 也为占位地址，因此不包含真实个人网站。它只负责浏览器内的键盘导航，不承担系统级自定义快捷键。

### 4. Mouseless 逃生舱

[`mouseless/config.yaml`](mouseless/config.yaml) 是通用示例，按 Mouseless 1.1.0 的配置结构对齐（`app_version: 1.1.0-preview.1`）：包含两套子网格布局——`position_based_columns`（`24×1` 与 `1×30` 条带网格，`10×3` 子网格，`subgrid_cols: 10` / `subgrid_rows: 3`）与面向竖屏的 `position_based_portrait`（`5×6` 竖屏网格，`5×6` 子网格，`subgrid_cols: 5` / `subgrid_rows: 6`）；同时保留 `monitor_assignment_mode: auto`、`keyboard_layout.code_to_char` 的标准美式键位表、`base_move_speed: 5.0`、移动/滚轮倍率、`HJKL` 移动、`Space` 左键 / `R` 右键 / `E` 中键、逗号句号斜杠滚动，以及 `OptionLeft tap` 自由模式。它不包含个人显示器分配、排除的输入设备、自定义键盘布局或本机路径，可按需修改。

它的定位是兜底：当 Karabiner 鼠标层没有覆盖某个界面，或者临时需要网格定位时，再进入 Mouseless；Mouseless 有独立入口（自身的网格与自由模式键位），不是只能从 Karabiner 触发。日常全局自定义键不在这里重复定义。

### 5. TypeScript 工程化验证

这是一份能实际构建、lint 与验证的配置，而不是只能看的片段：

- `rules.ts` 通过 `utils.ts` 里的 DSL 生成并提交 [`karabiner/karabiner.json`](karabiner/karabiner.json)（**生成文件为 `karabiner.json`**）。当前完整规则中，选中的 **`Default` profile** 实际生成 **53 条规则 / 152 个 manipulator**；未选中的 `Clean` profile 为 **1 条规则 / 1 个 manipulator**。数量以实际生成结果为准。
- `verify.sh` 依次做 JSON 解析、把 `rules.ts` 重新构建到临时目录后与已提交配置逐字节比对、若本机存在 `karabiner_cli` 则执行 `--lint-complex-modifications`、运行 Python `unittest` 检查结构、行为与通用秘密/路径边界，最后用隔离输入运行 `utils.ts` 自测。自测覆盖 `createHyperKey()`、`createVariableKey()`、`createVariableKeySubLayers()`、`createSimultaneousLayer()`、`window()`、`app()`、`open()`、`quit()`、`hammerspoon()` 等 DSL 辅助；`rules.ts` 同样直接调用这些辅助，`createVariableKeySubLayer()` 则通过 `createVariableKeySubLayers()` 测试覆盖。
- 目录根部的 [`verify.sh`](verify.sh) 再检查 Mouseless 1.1.0 YAML（版本、美式 `code_to_char` 键位表、列网格与竖屏网格、按键映射）、Vimium C JSON、八张 PNG（中英各四张，`1080×1440`，且无 PNG 文本元数据块）、README 图片引用是否存在，以及通用隐私扫描（默认模式 + 外部注入的 denylist 词）。
- 测试刻意不断言具体应用名、网站清单或精确规则/manipulator 数量，因此后续修改真实条目也不会造成误报。

![TypeScript 工程化与职责分层](assets/04-engineering.png)

## 来源与改进

本目录的 Karabiner 配置方法基于 [mxstbr/karabiner](https://github.com/mxstbr/karabiner)（MIT License，原作者 Max Stoiber）的 TypeScript DSL 与 `rules.ts → karabiner.json` 生成思路，保留 MIT 归属与许可声明。完整上游许可与修改说明见 [`karabiner/LICENSE.md`](karabiner/LICENSE.md)。

在此基础上的改进：

1. **通用子层抽象。** 用通用变量键子层（`createVariableKeySubLayers()`）与同时按键层（`createSimultaneousLayer()`，300ms 阈值）替代原固定 Hyper 子层写法，支撑 `Tab` 应用/窗口子层与 `Space` 导航鼠标层集中维护。
2. **Karabiner 原生鼠标控制。** 新增 `Space + S/D/F/G` 指针移动、`Space + V/C` 左右点击、`Space + M , . /` 滚动；`mouse_key` 的 x/y count 参数取 `768`，按 Mouseless free mode 默认节奏（`5px/tick`）的速度手感选取，不承诺固定像素速度。
3. **统一 Hammerspoon 调用。** 上游已有 `open()`、`window()`、`app()` 辅助；本目录新增 `quit()`（AppleScript）与 `hammerspoon()` 等辅助，`window()` 从上游 Raycast URL scheme 改为 `hammerspoon://window?action=...`，`app()` 应用启动统一走 `hammerspoon://app?name=...`；自定义触发键尽量集中在 Karabiner 层。
4. **工程化验证。** 新增 `verify.sh` 与生成一致性、JSON 解析、可选 `karabiner_cli` lint、映射行为、YAML/JSON 解析、图片尺寸和通用秘密/路径检查等测试，并提供 `yarn verify` 与根目录 `./verify.sh` 入口。

## 隐私与范围

本归档在 `karabiner/rules.ts` 中保留作者真实工作配置里的应用、网站与输入法条目（包括终端标识）。归档不包含凭据、API key、token 或个人文件系统路径；因此验证脚本**不会把真实应用或网站条目当作失败项**。

默认的通用文本扫描检查：绝对用户主目录路径、相对主目录的配置/代码路径、私钥块、token 类密钥、邮箱地址与 IPv4 地址；默认**不包含**项目特定的私有仓库名或内部主机名。如需检查这些词，请在验证时通过 `L1_PRIVACY_DENYLIST` 或 `L1_PRIVACY_DENYLIST_FILE` 从外部注入；注入词不会写入仓库。

## L1 与 L2 的交接

窗口管理快捷键定义在 Karabiner，底层执行由 Hammerspoon 承担：L1 只负责把 `Tab + W + <键>` 翻译成 `hammerspoon://window?action=...`。输入法切换、应用启动策略、窗口计算与 Hammerspoon 测试留到 L2 介绍。规则还会调用 `hammerspoon://switch-to-english` 与 `hammerspoon://switch-to-chinese`；L1 只保留触发定义，执行细节留给 L2。`hammerspoon://app?name=...` 同样只在这里约定入口。

## 快速开始与验证

```bash
cd L1-karabiner-mouseless/karabiner
yarn install          # 或 npm install
yarn build            # 由 rules.ts 生成 karabiner.json
yarn verify           # JSON 解析、临时目录重建一致、可选 lint、unittest、utils 自测

cd ..
./verify.sh           # 额外校验 Mouseless 1.1.0 YAML（列网格 + 竖屏网格）、Vimium C JSON、8 张 PNG（中英各 4 张）、README 图片引用、通用隐私扫描
```

- `karabiner/karabiner.json` 是生成并提交的配置；改键位请编辑 `rules.ts` 或 `utils.ts`，再运行 `yarn build`，不要手改 JSON。
- 本机没有 `karabiner_cli` 时，`yarn verify` 会明确打印 `SKIP` 跳过 lint，其余检查照常执行；在安装了 Karabiner-Elements 的 macOS 上会自动执行 `--lint-complex-modifications`。
- 验证脚本不引用任何私有仓库的 Hammerspoon 测试路径。
- Vimium C 与 Mouseless 文件是通用示例，可按自己的机器和浏览器调整。

## 文件清单

```text
L1-karabiner-mouseless/
├── README.md                          # 英文主说明
├── README-zh.md                       # 中文说明
├── verify.sh                          # 整包校验：YAML / JSON / PNG / 隐私边界
├── assets/
│   ├── README.md
│   ├── 01-cover.png                   # 封面（中文版）
│   ├── 01-cover-en.png                # 封面（英文版）
│   ├── 02-space-layer.png             # Space 导航与鼠标层（中文版）
│   ├── 02-space-layer-en.png          # Space 导航与鼠标层（英文版）
│   ├── 03-window-handoff.png          # 窗口管理与 L1→L2 交接（中文版）
│   ├── 03-window-handoff-en.png       # 窗口管理与 L1→L2 交接（英文版）
│   ├── 04-engineering.png             # TypeScript 工程化与职责分层（中文版）
│   └── 04-engineering-en.png          # TypeScript 工程化与职责分层（英文版）
├── karabiner/
│   ├── LICENSE.md                     # 上游 MIT 许可与修改说明
│   ├── package.json
│   ├── yarn.lock
│   ├── types.ts                       # Karabiner JSON 类型
│   ├── utils.ts                       # DSL 辅助与 Hammerspoon URL scheme
│   ├── rules.ts                       # 完整 Karabiner 规则（构建入口）
│   ├── karabiner.json                 # 由 yarn build 生成并提交
│   ├── verify.sh                      # Karabiner 规则校验
│   └── tests/
│       ├── test_rules.py              # 结构、行为与通用隐私 unittest
│       └── test_utils.ts              # 辅助函数自测
├── mouseless/
│   └── config.yaml                    # 通用 Mouseless 1.1.0 示例（含竖屏网格）
└── vimium-c/
    └── settings.json                  # 通用 Vimium C 示例
```

**归档状态。** L1 归档已能基于本目录规则构建并验证。窗口管理、应用启动策略与输入法切换的具体执行在 L2 展开。

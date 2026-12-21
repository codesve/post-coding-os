# L3 · Rex 终端与远程会话

[English](README.md) | [中文](README-zh.md)

[← Part 0 · 七层全景图](../README.md)

L3 是这套工具栈里的终端层：**为什么从 Kitty + Tmux 切到 Rex**、**如何让本机 Mac 与远端主机 `remote-host` 上的会话持久运行**，以及**怎样用手机 App 接续长任务，并用一份极简 Zsh 快速起步**。`Ctrl+A` 前缀和多年的 tmux 肌肉记忆都保留了下来，换掉的只是底下的会话层。

**配图顺序** · 01 总览 → 02 快捷键迁移 → 03 多机远程会话 → 04 手机接续与 Zsh

![Rex 终端与远程会话：tmux 快捷键迁移、多机远程会话、手机接续与极简 Zsh](assets/01-cover.png)

## 1. 为什么从 Kitty + Tmux 切到 Rex

原来的工作流是用 Kitty 启动并自动连进 tmux，前缀键是 `Ctrl+A`。分屏、窗格切换、调整尺寸、可排序的会话浏览器，以及 TPM 里的 resurrect 和 continuum 插件，全部放在终端配置和一组 Shell 脚本里。单机用起来很顺手，但当时只是把 Kitty 这个终端模拟器与 tmux 自己的客户端 / 服务端叠在一起，想从另一台设备接上同一份工作，就得再加一层。

tmux 自身其实已经把终端界面（附着其上的 tmux 客户端）与会话宿主（tmux 服务端）分开了，之前只是把这对客户端 / 服务端再叠在 Kitty 这个终端模拟器里。Rex 延续客户端 / 服务端的分工，但把客户端做成了原生 App：**Rex for Mac** 基于 libghostty 内核渲染终端并直接连接服务端，**Rex Server** 负责保存会话、标签页、窗格、屏幕状态和回滚内容。本机 Mac 自带一个本地服务端，其他机器上的服务端也能被同一个客户端连接，还可以用 Rex for iOS 接入。关掉 App 或网络断开，都不会让会话里的程序停下来。

归档的 [`rex/init.lua`](rex/init.lua) 用 Lua 保留了 `Ctrl+A` 前缀和日常动作。`rex config check` 加载结果是 **59 条绑定**、**10 个自定义动作**：其中 5 个是目录与重命名辅助动作，4 个是方向调整动作，剩下 1 个是复制快照动作。这是一份实际在用的个人键位配置，不是完整的 tmux 模拟器。

### 快捷键迁移

![Kitty + Tmux 与 Rex 对照：保留 Ctrl+A 前缀，由 Rex 接管会话、标签页与窗格](assets/02-keymap-migration.png)

| 动作 | Kitty + Tmux 习惯 | 本归档中的 Rex 绑定 |
| --- | --- | --- |
| 新建会话 | `Ctrl+A → N` | `Ctrl+A → N`（再用 `Ctrl+A → $` 改名） |
| 会话选择器 | `Ctrl+A → s` / `S` / `Space` | `Ctrl+A → s` / `S` / `Space` |
| 下一个 / 上一个会话 | `Ctrl+A → n` / `p` | `Ctrl+A → n` / `p` |
| 在当前目录新建标签页 | `Ctrl+A → c` | `Ctrl+A → c` |
| 向右 / 向下分屏 | `Ctrl+A → \|` 或 `%` / `Ctrl+A → -` 或 `"` | `Ctrl+A → \|` 或 `%` / `Ctrl+A → -` 或 `"` |
| 按方向切换窗格焦点 | `Ctrl+A → 方向键` | `Ctrl+A → 方向键`（到布局边缘会循环） |
| 在 Shell 中切换窗格 | `Ctrl+H/J/K/L` | `Ctrl+H/J/K/L`（编辑器与 TUI 中按键透传给程序） |
| 调整窗格大小 | `Ctrl+A → h/j/k/l`、`Ctrl+方向键` | `Ctrl+A → h/j/k/l`、`Ctrl+方向键`（每次 5%） |
| 最大化 / 还原窗格 | `Ctrl+A → m` 或 `z` | `Ctrl+A → m` 或 `z` |
| 平分布局 | `Ctrl+A → =` 或 `E` | `Ctrl+A → =` 或 `E` |
| 复制 / 粘贴 / 搜索 | `Ctrl+A → [` / `]` / `/` | `Ctrl+A → [` / `]` / `/` |
| 按目录重命名会话或标签页 | `Ctrl+A → R` / `W` | `Ctrl+A → R` / `W` |
| 关闭窗格 / 标签页 | `Ctrl+A → x → y` / `& → y` | `Ctrl+A → x → y` / `& → y` |
| 重载配置 / 发送清屏 | `Ctrl+A → r` / `Ctrl+A → Ctrl+L` | `Ctrl+A → r` / `Ctrl+A → Ctrl+L` |

与 tmux 有意不同的地方：

- `N` 直接新建会话，再用 `$` 改名，没有同名复用的询问流程；`S` 打开原生会话选择器，不再附带旧版的 `J/K` 前缀排序脚本；`Space` 也是打开选择器，不是切回最后活跃会话。
- `Ctrl+\` 按布局顺序切到前一个窗格，不是完整的最后活跃窗格历史；`Ctrl+A → Ctrl+T` 切换的是 Rex 侧栏，不是 tmux 状态栏。
- 调整分隔线每次移动 **5%**，连续调整需要重新按前缀，不模拟 tmux 的 repeat-time；分屏后不会自动平分，需要按 `Ctrl+A → =`。
- 没有 TPM、resurrect、continuum 或 detach 的映射；关闭窗格或标签页需要按 `y` 确认，按 Esc 可以取消。
- `Ctrl+A → [` 会在原终端进入 Rex 原生复制模式；旧的只读快照视图仍可从命令面板的 **Open Copy Snapshot** 打开，由 [`rex/copy_mode.lua`](rex/copy_mode.lua) 与 [`rex/copy_view.lua`](rex/copy_view.lua) 实现。
- `Ctrl+H/J/K/L` 与 `Ctrl+方向键` 在前台进程命中透传应用名单（Neovim、`view`、fzf、Agent CLI、Python、Node）或处于备用屏幕时，会透传给前台程序（终端状态检查失败时也透传）；否则在前面是 Shell 时，用于切换窗格或调整大小。

### 归档的 Rex 文件

| 文件 | 作用 |
| --- | --- |
| [`rex/init.lua`](rex/init.lua) | 59 条按键绑定与 10 个自定义动作；保留 `Ctrl+A` 前缀、按目录分屏与重命名辅助动作，以及应用感知的按键透传 |
| [`rex/copy_mode.lua`](rex/copy_mode.lua) | 捕获回滚内容，在 Rex 临时浮动层里打开只读查看器 |
| [`rex/copy_view.lua`](rex/copy_view.lua) | 复制快照使用的独立 Neovim 查看器；不加载编辑插件，也不写会话文件 |
| [`rex/themes/tokyo-night.conf`](rex/themes/tokyo-night.conf) | Rex 使用的 Tokyo Night 配色 |

使用时，把 [`rex/`](rex/) 里的内容复制到 Rex 配置目录 `${XDG_CONFIG_HOME:-$HOME/.config}/rex/`（设置了非空 `XDG_CONFIG_HOME` 时为 `$XDG_CONFIG_HOME/rex/`，否则为 `$HOME/.config/rex/`），并在运行服务端的机器上检查、重载配置；`rex config reload` 通过远程连接会被拒绝：

```sh
rex config check "${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua"
rex config reload
```

如果想在终端应用里把左 Option 当作 Alt、右 Option 继续输入 macOS 特殊字符，可在 Rex for Mac 的 **Settings → Terminal → Keyboard → Option Key** 中设为 `left_sends_alt`。字体、主题导入和侧栏布局属于原生 App 设置，不在 `init.lua` 里配置。

## 2. 多机远程持久化会话

![本机 Mac 与 remote-host Rex Server 的拓扑、断线重连行为与通用 remote-host Lua 示例](assets/03-multi-host.png)

一个 Rex 客户端可以连接一个或多个 Rex Server。本机 Mac 自带本地服务端；其他机器可以在 Linux、FreeBSD 或 Windows 上运行 Rex Server。Linux 远端主机以系统服务方式运行时，即使没有客户端连接，会话也会继续留在主机上。远程访问支持 SSH 或 Tailscale；建议先从 SSH 开始，它复用现有 SSH 登录身份，而且网络上只需要开放 sshd。

会话状态保存在服务端，而不是某个 App 窗口里：

- **客户端断开：** 关掉 Mac App、断网或锁屏，都不会结束服务端上正在运行的程序。
- **换设备重连：** 再次连接后看到的是同一批会话、标签页、窗格和回滚内容；另一台 Mac 或 Rex for iOS 打开的是已有会话，而不是从头再来。
- **服务端重启：** Rex 会恢复会话、标签页、窗格及其名称和保存的历史；支持恢复协议或命中受信任恢复规则的程序会重新启动，其余程序则回到原工作目录，以一个新的 Shell 出现。

远端主机声明只提供一份**通用占位示例**，不是某台真实机器的私有配置：

```lua
rex.host{
  label = "remote-host",
  endpoints = { "ssh://remote-host" },
}
```

[`examples/remote-host.lua`](examples/remote-host.lua) 就是这段配置，[`examples/README.md`](examples/README.md) 说明了如何把 `remote-host` 换成自己的 SSH 别名。`remote-host` 是刻意使用的占位名；真实主机名、端口、用户名、IP 地址和密钥都应留在仓库之外。SSH 端点直接使用本机正常的 SSH 配置和密钥。命令行里可以这样引用：

```sh
rex hosts add remote-host ssh://remote-host
rex hosts check remote-host
rex -S remote-host session ls
```

目标 Linux 主机支持 systemd 时，可以在本机 Mac 上运行 `rex server install --label remote-host ssh://remote-host` 远程安装服务端，执行前先逐条确认工具打印的远程命令。Mac App 里通过 **Add Remote Host…** 添加同一地址即可。

## 3. 手机接续与极简 Zsh

![Rex for iOS 在手机上接续同一份服务端会话，四文件极简 Zsh 模板让本地 Shell 快速启动](assets/04-mobile-zsh.png)

**手机接续。** Rex for iOS 运行在 iPhone 和 iPad 上，本身不内置服务端，只连接你添加的服务器，比如 `remote-host` 或已经配对的 Mac。配对时，在 Mac 打开 **Settings → Server → Pair from Another Device** 生成二维码，用手机扫描；也可以在 iOS 的 **Settings → Remote Hosts** 里添加 `remote-host`。iOS App 会自行管理 SSH 密钥和受信任的主机密钥。因为会话本来就在服务端运行，手机上打开后看到的是同一组标签页、窗格和回滚内容，长构建或 Agent 任务无需重新开始。

**极简 Zsh 模板。** [`zsh/`](zsh/) 是一份便携、已脱敏的快速启动模板，从实际在用的配置整理而来，不是逐字节复制的机器专用文件。它不依赖任何插件框架：对 `path` 和 `fpath` 去重，只解析一次 Homebrew 前缀，初始化补全，保留一份小型共享历史和方向键历史搜索；可选插件按文件是否存在决定是否加载，可选 CLI 集成都加了保护，最后才初始化 Starship 和 mise。Rex CLI 的 `REX_BIN_DIR` 放在最后，确保命令行与服务端版本一致。

| 文件 | 作用 |
| --- | --- |
| [`zsh/.zshenv`](zsh/.zshenv) | 所有 Zsh 进程的最小环境：有 Cargo 环境时加载，加入本地可执行目录和 mise shims |
| [`zsh/.zprofile`](zsh/.zprofile) | 登录 Shell 的 Homebrew 环境，以及供 App、Agent 和 Hook 使用的 mise shims |
| [`zsh/.zshrc`](zsh/.zshrc) | 交互式 Shell：补全、历史、可选插件、`eza` / `zoxide` / `fzf` / `bat` / Git 别名、Starship、mise 与 Rex PATH |
| [`zsh/starship.toml`](zsh/starship.toml) | 朴素提示符，显示目录、Git 分支与状态、语言版本和命令耗时 |

确认目标机器现有的 Shell 配置后，再复制这些文件：

```sh
cp zsh/.zshenv zsh/.zprofile "$HOME/"
cp zsh/.zshrc "$HOME/.zshrc"
mkdir -p "$HOME/.config" && cp zsh/starship.toml "$HOME/.config/starship.toml"
```

## 校验

[`verify.sh`](verify.sh) 用英文输出 `PASS` / `SKIP` / `FAIL`，覆盖配置语法、8 张 PNG 配图、README 引用和隐私边界扫描。

```bash
cd L3-rex-terminal
./verify.sh

# 可选：从外部注入隐私禁词（不会写入仓库）
L3_PRIVACY_DENYLIST="private-term" ./verify.sh
L3_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh
```

脚本需要 `bash`、`python3`（3.11 及以上，用于 `tomllib`）、`zsh` 和 `luac`；如果本机有 `rex`，还会运行 `rex config check`，没有该命令时输出 `SKIP` 跳过。PNG 校验确认恰好 8 个文件、尺寸为 `1080 × 1440`、分块 CRC 完整，且不含 `tEXt` / `iTXt` / `zTXt` 文本元数据块。README 校验确认 `README.md` 引用了 4 张 `-en.png`、`README-zh.md` 引用了 4 张中文 `.png`、`assets/README.md` 列出全部 8 张，并检查相对链接可以解析。隐私扫描检查绝对用户路径、主目录相对配置路径、私钥块、令牌类取值、凭据赋值、Bearer 令牌、邮箱地址与 IPv4 地址；外部注入的禁词按大小写不敏感匹配，且不会在输出中回显。

## 隐私与范围

本归档不包含凭据、API Key、Token、私钥、绝对用户路径、私有仓库名、内部主机名、IP 地址、个人邮箱或个人账号句柄。`remote-host` 是通用占位名，也没有写入真实 SSH 别名、端口或私钥路径。项目专用禁词可在校验时通过 `L3_PRIVACY_DENYLIST` 或 `L3_PRIVACY_DENYLIST_FILE` 外部注入，注入词不会存入仓库。

归档与文档中保留的通用工具、产品名称清单如下，便于核对：**Rex**、**Rex for iOS**、**Kitty**、**libghostty**、**Tmux**、**Zsh**、**Bash**、**Neovim**、**Vim**、**Starship**、**Homebrew**、**mise**、**Cargo**、**eza**、**zoxide**、**fzf**、**bat**、**Git**、**Python**、**Node**、**SSH**、**Tailscale**、**Linux**、**FreeBSD**、**Windows**、**systemd** 与 **macOS**。`rex/init.lua` 和 `rex/copy_mode.lua` 里的 `com.superlogical.terminal`、`com.superlogical.terminal.shell` 是 Rex 自己的终端块类型标识；`rex/copy_view.lua:27` 中的 `/usr/bin/pbcopy` 是本机 macOS 复制辅助命令。它们都不是账号标识。`rex/init.lua` 还会匹配前台进程名 `claude`、`codex`、`agy`、`antigravity` 与 `gemini`，用于按键透传。

`zsh/` 是便携模板而不是个人 Shell 文件的原始副本：无关工具链、机器专用路径和本地 Hook 已移除，可选集成通过命令检查决定是否启用。`examples/` 明确是通用占位示例，单独存在时不会配置好一台可连接的远程主机。

## 文件结构

```text
L3-rex-terminal/
├── README.md                          # 英文主说明
├── README-zh.md                       # 中文说明
├── verify.sh                          # 配置 / PNG / README / 隐私校验
├── assets/
│   ├── README.md                      # 8 张配图说明
│   ├── 01-cover.png                   # 封面（中文）
│   ├── 01-cover-en.png                # 封面（英文）
│   ├── 02-keymap-migration.png        # 快捷键迁移（中文）
│   ├── 02-keymap-migration-en.png     # 快捷键迁移（英文）
│   ├── 03-multi-host.png              # 多机远程会话（中文）
│   ├── 03-multi-host-en.png           # 多机远程会话（英文）
│   ├── 04-mobile-zsh.png              # 手机接续与 Zsh（中文）
│   └── 04-mobile-zsh-en.png           # 手机接续与 Zsh（英文）
├── rex/
│   ├── init.lua                       # 59 条绑定、10 个自定义动作
│   ├── copy_mode.lua                  # 回滚快照打开逻辑
│   ├── copy_view.lua                  # 独立只读查看器
│   └── themes/
│       └── tokyo-night.conf           # Tokyo Night 配色
├── zsh/
│   ├── .zshenv                        # 最小环境与 mise shims
│   ├── .zprofile                      # 登录 Shell 环境
│   ├── .zshrc                         # 快速启动的交互式 Shell 模板
│   └── starship.toml                  # 极简提示符
└── examples/
    ├── README.md                      # 占位示例用法与安全说明
    └── remote-host.lua                # 通用 rex.host 声明
```

[MIT 许可证](../LICENSE)

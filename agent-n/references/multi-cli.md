# 多 CLI 适配器（@codex / @claude / @agy）

本文件只讲“怎么把任务送到本机 CLI 执行端并把结果拿回来”。职责边界和验收规则以 SKILL.md 为准。

## 前置检查（用前必做）

各 agent 的安装路径和版本因机器而异，用前统一用 `command -v` 和 `--version` 核对，不假设已安装：

- `codex` / `claude` / `agy`：分别核对 CLI 是否可用、版本几何。
- `ahub-cli` / `agent-hub`（来自 someonegg/agent_hub）：`command -v ahub-cli` 和 `ahub-cli --version`。
- `tmux`：Hub 创建/恢复会话依赖它，`tmux -V` 核对。
- `agy` 只有在其配置目录 `~/.gemini/antigravity-cli` 存在时才会被 Hub 注册，否则 `@agy` 不可用。

### 服务前提（硬前提，否则所有 CLI 调用失败）

`ahub-cli` 的 `agent list` / `project list` / `session *` 全部通过 HTTP 连本地 Hub 服务（默认 `http://127.0.0.1:4173`）。**服务没起时全部返回 `ECONNREFUSED` 类的 `query_failed` 错误**，这不是 agent 失败。

- 用前检查：`curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:4173/` 返回 200/302 即在跑（`/` 跳 UI，302 正常）。
- 没起则后台启动 `agent-hub`（长期常驻，别用一次性命令跑）；启动后重新核对。
- 地址优先级：`--url` → `AGENT_HUB_URL` → `http://127.0.0.1:4173`。HTTPS 私有 CA 先设 `NODE_EXTRA_CA_CERTS`。

## 通道选择优先级（前台可见窗口优先，避免黑盒）

- **原则**：默认**优先走前台可见窗口**（让用户在桌面端/终端里能直接看到运行和对话过程），**不默认走后台黑盒**；只有当目标端没有前台窗口通道、或用户明确要求后台并发时，才降级到后台通道。
- **路线 A（Codex 首选）Codex 桌面端 MCP 桥接（仅 `@codex`，前台可见窗口）**：通过 `list_codex_threads` / `send_to_codex_thread` 直接发到 Codex 桌面端前台窗口。
- **路线 B（纯桌面窗口通用前台）OS 无障碍控窗（如 `macos-harness`）**：面向 Cursor、Windsurf、Claude 桌面端等没有专属 MCP 桥的桌面应用，直接往可见窗口输入框派单，不抢鼠标焦点。
- **路线 C（可见终端/调度层）Agent Hub（`ahub-cli` + `tmux`）**：支持 `@codex` / `@claude` / `@agy` 统一会话管理；可通过 `tmux` 窗口观察过程，适合多端并发或需要程序化读回的场景。
- **路线 D（标准扩展）ACP 协议适配器**：目标 Agent 或编辑器支持 Agent Client Protocol（JSON-RPC 2.0）时使用。
- **路线 E（黑盒兜底）直连 CLI（`codex exec` / `claude -p`）**：无上述任何前台窗口或调度通道时才降级使用，且须提前告知用户这是后台黑盒模式。
- **硬约束**：同一任务的派工与返工只走同一条通道，不混用、不静默切换；用户明确指定某条通道时以用户为准。

## 路线 A：Agent Hub（推荐）

上游开源项目：`https://github.com/someonegg/agent_hub`，自带 `ahub-ctrl` skill 供主控 agent 调用。

### 何时用

- 用户指定的 agent 是 Codex、Claude Code 或 Antigravity CLI。
- 需要会话持久化、恢复、并发管理、结构化 JSON 输出、tmux 终端观察时。
- `ahub-cli` 已安装且 Hub 服务在跑（默认 `http://127.0.0.1:4173`）。

### 环境检查

- `command -v ahub-cli` 和 `ahub-cli session --help` 核对可用命令，报告缺失能力；安装/启动服务只在用户授权后做。
- 地址优先级：`--url` → `AGENT_HUB_URL` → `http://127.0.0.1:4173`。HTTPS 私有 CA 时先设 `NODE_EXTRA_CA_CERTS`。
- Hub 默认读 `~/.codex` 和 `~/.claude`，检测到 `~/.gemini/antigravity-cli` 时显示 agy 会话。

### 派工流程

1. 解析项目绝对路径：绝对路径直接核对存在后使用；非绝对路径用 `ahub-cli project list --json` 按目录名唯一匹配，多匹配让用户选，不拿当前工作目录猜。
2. 解析 agent：`@codex` / `@claude` / `@agy` 用 `ahub-cli agent list --json` 匹配 nickname 和 runtime name，唯一匹配才传 `--agent`，否则让用户选。
3. **查项目空间（硬规则，先于建会话）**：用 `ahub-cli project list --json` 在目标 agent 侧查找与当前项目同路径/唯一同名的项目空间。有 → 在该空间内建或复用会话，不另起平行空间；没有 → 才新建指向同一项目目录的空间。绝不在不同 agent 里为同一项目散落多个空间。
4. **有无绑定会话（硬规则）**：确定项目空间后，用 `ahub-cli session list --project /absolute/project --json` 查该空间下是否有可用会话。**关键区分**：只有“本次主控会话里已有明确 sessionId（上一轮留下或用户指定）”才算“已绑定”可 resume；主控方新开会话、手上没有任何 sessionId 时，即使 list 返回了最近的会话也**不算绑定**，必须问用户。没有已绑定会话 → 不得擅自新建、不得拿 list 里最近的会话自动绑定、更不得猜会话 ID，先问用户二选一：**自动创建新会话** 或 **提供会话 ID 绑定**。用户授权过“以后自动新建不用问”才可直接建。
   - **核对会话归属**：对用户给的会话 ID，用 `ahub-cli session inspect SESSION_ID --json` 读它的 `projectDirectory` / `workingDirectory`，确认与当前项目绝对路径一致才绑定；不一致就如实告知并请用户确认，不悄悄绑到别的空间。
5. 建会话或恢复：
   ```bash
   ahub-cli session create --project /absolute/project --agent <nickname> --permission-mode auto --json
   # 恢复已知会话（保留原 Agent 和目录）：
   ahub-cli session resume SESSION_ID --permission-mode auto --json
   ```
   `--permission-mode`：`default` 保留原生配置，`auto` 原生自动批准（默认用这个），`yolo` 绕过审批。成功意味着会话 observed live / connected / idle。保存返回的 `sessionId` 与 tmux（`socketPath`、`sessionName`）。
6. 设基线：`ahub-cli session inspect SESSION_ID --json`，若有 `hasMore` 继续 `--after` 翻完，保存最后的 `nextAfter` 作为基线。
7. 派工：五块派工单写进文件，用 stdin 避免引号问题：
   ```bash
   ahub-cli session send SESSION_ID --stdin --json < /absolute/task.txt
   ```
   `sent` 只表示送达，不代表完成。
8. 观察：`ahub-cli session inspect SESSION_ID --after BASELINE --follow --count 10 --json`，逐行解析 NDJSON；保留最新 `nextAfter`。**实测返回结构**：顶层有 `session` / `interaction` / `items` / `nextAfter` / `hasMore`；消息正文在 `items[]` 里，字段是 `kind`（message）、`role`（user/assistant）、`phase`（`update`=进度 / `response`=最终回复 / `null`=用户输入）、`markdown`（正文文本）。**正文要读 `markdown` 字段**，不是 `text`/`message`/`content`——读错字段会得到空文本。另可用 `--limit 300`（不加 follow）一次性读全量，更适合读取最终回复。idle 或 response 都不单独代表完成，继续按验收标准核对真实成果。执行工具支持后台时用持续 follow，否则有限轮次后从最后 `nextAfter` 继续。
9. 交互式提问/Plan：确认 `connected` 且 `idle`，用 `terminal` 看当前提示，按菜单用 `keys`（如 `ahub-cli session keys SESSION_ID 1 --json`），需要确认时再单独发 Enter。也可中断后把答案组织好一次性 `send`。
10. 中途调整：`connected and working` 时继续观察；要改方向用 `interrupt SESSION_ID`，等回到 connected/idle 再输入。断开或未知状态先诊断。`send` 首字符是 `/` 或 working 状态下强制输入要 `--force`。
11. 收尾：验收通过后按用户要求才 `exit SESSION_ID`（结束会话）或 `delete`（永久删除历史），不自动做；uncertain 的 exit 先核实再宣称成功。

### 陷阱

- `--json` 优先；exit code 0 表示命令成功，不代表任务完成；1 确定失败；2 表示写入结果不确定，先查状态再重试，避免重复建会话/重复发送。
- 超时：默认 create --worktree 120s，普通 create/resume 60s，exit/archive/delete 45s，其余 15s；`inspect --follow` 每次请求默认 30s 无总时限。
- tmux 异常诊断用 `tmux -S SOCKET capture-pane -p -t =SESSION_NAME:`，不要绕过 CLI 直接往 pane 发任务。
- **嵌套沙箱下 tmux 装不上时的手动装配（实测 2026-12-01）**：受限环境里 `brew install tmux` 可能因 brew 内部 `sandbox-exec` 被拒（`Operation not permitted`），`HOMEBREW_NO_SANDBOX` / `HOMEBREW_AVOID_NESTED_SANDBOXING` / 自定义 prefix 都可能无效（进程被 kill，exit 137）。可行的兜底：手动装配缓存里的 bottle——解压到 `<brew prefix>/Cellar/<name>/<ver>`，把二进制和文本里的 `@@HOMEBREW_PREFIX@@` 占位符替换为真实 prefix（Mach-O 里按 C 字符串等长替换、多余字节补 `\0`），建 `<brew prefix>/opt/<name>` 软链，再对所有改过的 dylib 和 tmux 执行 `codesign --force --sign -`（**不做这步会因签名失效被 dyld 以 SIGTERM/137 杀掉**）。依赖：libevent / ncurses / utf8proc / jemalloc。验证：`tmux -V` 有版本输出。若环境能正常 `brew install`，直接装即可，不必手动。

## 路线 B：Codex 桌面端 MCP 桥接（仅 `@codex`，可见窗口模式）

### 何时用

- 用户希望任务在 Codex 桌面端前台窗口可见运行（不走后台黑盒 `codex exec`）。
- 当前环境已挂载提供 `list_codex_threads` / `send_to_codex_thread` 的 MCP 服务，且未启用 Agent Hub 或用户明确指定走桌面可见窗口。

### 派工流程

1. **先查线程与项目空间**：调用 `list_codex_threads`（优先传 `cwd` 为当前项目绝对路径过滤，必要时配合 `query`），核对是否存在同一项目目录的可见线程。
2. **严格锁定唯一 `threadId`**：遵循 `SKILL.md` 会话绑定硬规则——主控新开会话无已绑定 `threadId` 时，严禁默认沿用列表里最近的线程；若匹配不唯一或没有对应线程，先向用户确认（由用户指定唯一 `threadId`，或在 Codex 桌面端新建对话后再派单）。
3. **精确派单到可见窗口**：调用 `send_to_codex_thread`，优先传精确 `threadId`（辅以 `cwd` 防歧义，避免仅靠易重名的 `threadTitle`），将五要素派工单与回报要求写入 `prompt`。
4. **单向桥接的后台自动监听闭环**：该 MCP 桥接属于单向投递，无法直接通过 MCP 读取窗口回复。`send_to_codex_thread` 成功只代表已送达，绝不等于完成。主控派单后**必须立即在后台挂起自动监听脚本**（记录派单前基线，轮询目标产物文件/工作区 `git status`/会话落盘变化；若单轮监听超时，自动重新挂起新一轮监听），待检测到执行端完成并收到反馈后，主控自动唤醒并独立检查本地文件改动、`git diff`、测试结果完成验收；若不合格，继续沿用同一 `threadId` 返工并重新挂起监听。

### 陷阱

- 不传 `cwd` 过滤容易串到其他项目的线程；仅传 `threadTitle` 在重名时会失败或歧义。
- 不可把该通道包装成“已程序化读取回复”；等待用户通知期间，主控不要自己下场改代码或重复派单。

## 路线 C：ACP 标准协议适配器（跨客户端标准化）

### 何时用

- 目标 Agent 或编辑器支持 Agent Client Protocol（ACP），且本机已安装对应的 ACP Client CLI / 桥接器。

### 接口与派工要点

- **协议流**：走 JSON-RPC 2.0（默认子进程 `stdio`，也支持 HTTP/SSE 与 WebSocket），标准生命周期为 `initialize` → `session/new` → `session/prompt` → 通过 `session/update` 反向流式接收文本、工具调用和计划。
- **派工与验收**：将五要素派工单通过 `session/prompt` 发送，持续读取 `session/update` 直到本轮结束；仍须按 `SKILL.md` 独立核对真实文件与测试结果，不把协议返回结束当成验收通过。

## 路线 D：OS 无障碍控窗（纯桌面窗口兜底，如 `macos-harness`）

### 何时用

- 目标桌面端（如 Cursor、Windsurf 等）既没有 MCP Bridge 也没有 ACP / Agent Hub，且用户要求直接把任务指派到其可见桌面窗口中运行。
- 仅在协议路线均不可用时作为兜底，不替代 Agent Hub 或 MCP Bridge。

### 前置与派工要点

- **前置检查**：确认本机已安装 `macos-harness` 等无障碍控窗 CLI，并已获得 macOS **辅助功能（Accessibility）** 与 **屏幕录制（Screen Recording）** 权限。
- **静默控窗**：通过 `get_app_state` 读取目标窗口的带编号无障碍树（a11y tree），用 `click` / `paste` / `type_text` / `press_key` 将五要素派工单注入目标窗口输入框并发送（事件直接注入目标 App 进程，不抢鼠标和前台焦点）。
- **陷阱**：Electron / WebView 套壳应用可能拿不到 URL 或部分内部元素；无法程序化保证读回完整结构化回复时，需结合窗口文本/截图及本地文件改动（`git diff`、测试）做独立验收；不可在用户未授权时强行切换或关闭其他运行中的窗口。

## 路线 E：直连 CLI（无上述调度与窗口通道时）

无 `ahub-cli` 且不使用桌面端 MCP 时才降级直接调用 CLI，并提前如实说明局限：**没有跨会话的会话编号/恢复/并发管理，主控要自己保存会话 ID、自己判断何时结束**；验收规则不变。

- Codex：`codex exec "<任务>"` 或 `codex` 交互会话。若配置了 custom provider 代理，历史线程硬编码了失效的 `model_provider` 会因无凭证 401，需新开会话；这是已知限制，不是执行端失败的证据。
- Claude Code：`claude -p "<任务>"` 非交互打印模式，或交互会话。
- Antigravity：`agy` 按自身 CLI 参数执行；文件名必须是 `agy` 才被识别。
- 直连时把五块派工单作为单个任务消息传入，要求执行端回报状态、成果路径和验证证据；主控自己读真实成果验收。
- 直连 CLI 的结果完整性弱于 Agent Hub：没有统一的会话观察接口，不要声称“已用调度层验收”，只说实际做了什么检查。

## 新执行端怎么接（六步通用流程）

用户要求接入表外 agent 时，按此顺序验证，不凭空声明支持：

1. **发现能力**：`command -v <agent>`、`--help`、`--version`，确认能否非交互接收任务、能否输出结构化结果。
2. **建会话**：找到该 agent 的持久化/会话机制（如 CLI 的 thread/session），记录会话 ID 和真实工作目录。
3. **派工**：把五块派工单送入，确认送达回执，不把送达当完成。
4. **观察**：用该 agent 的输出/日志/状态接口做有界等待，记录轮次和来源。
5. **验收**：回到 SKILL.md 的独立验收规则，读取真实成果；不合格沿用原会话返工。
6. **清理**：按用户要求结束或保留会话，记录本适配器的命令和陷阱。

六步都验证通过后，才在 SKILL.md 的适配器表里增加该 agent；验证失败时如实报告卡在哪一步。

## 与其他适配器的共同边界

- 用户指定 agent 缺配置时如实说明并请用户选择，不静默替换执行端。
- 多个执行端对项目同一目录并行时，划分不重叠文件范围（或使用独立 `git worktree` 隔离），避免互相覆盖。
- 主控不代写执行端成果、不冒充其回报；执行端自述不代替验收。

## Antigravity 主控三端协同速查（@workbuddy / @codex / @claude）

当 Antigravity（`agy`）作为主控同时指挥多端协作时，**默认优先走前台可见窗口**：

| 执行端 | 首选通道（前台可见） | 备选通道（无前台或需并发时） | 关键防坑 |
| --- | --- | --- | --- |
| `@workbuddy` | `agent-hub` / `workbuddy` MCP（桌面可见会话） | — | 必须显式传 `workspace` 与 `sessionId`；新会话先建或问用户，禁捞最近会话 |
| `@codex` | `codex-desktop` MCP（前台可见窗口） | `ahub-cli`（Agent Hub + `tmux` 可见终端） | 走 `codex-desktop` 时为单向投递，需锁定 `threadId` 并在用户通知完成后独立验收 |
| `@claude` | `ahub-cli`（`tmux` 可见终端）或桌面端无障碍控窗 | `claude -p` 直连 CLI（黑盒兜底） | 并行改同仓时配合 `git worktree` 或严格划分文件范围 |
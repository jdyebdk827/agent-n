# WorkBuddy 桌面适配器（@workbuddy）

本文件只讲“怎么把任务送给桌面 WorkBuddy 并把结果拿回来”。主控/执行端职责边界、验收规则以 SKILL.md 为准，这里不重复。

## 连接与恢复

- 使用现有 `workbuddy` MCP，主路线 `desktop-queue`。首次安装、无工具或连接异常时才读旧版连接流程（本目录历史 `setup.md` 内容已并入本页下方“首次连接”）。自动多项目接入要求完整 Gateway v0.6.0；Skill 本身不包含桥接程序。
- **项目空间与会话绑定（硬规则，先于建会话）**：确定业务项目绝对目录后，先用 `workbuddy_list_workspaces` 在 WorkBuddy 侧查找同路径/唯一同名的现有项目空间。有 → 在该空间内创建或复用会话，不另起平行空间；没有 → 才用 `workbuddy_ensure_workspace({workspace})` 新建指向同一项目目录的空间。确定空间后若没有已绑定会话，不得擅自新建或猜 sessionId，先问用户二选一：**自动创建新会话** 或 **提供会话 ID 绑定**；用户明确授权过“自动新建不用问”才可直接建。
  - **核对会话归属**：对用户给的 sessionId，用 `workbuddy_ensure_workspace({workspace, sessionId})` 或 health/工作区列表读回该会话的真实工作目录，确认与当前项目绝对路径一致才绑定；不一致就如实告知并请用户确认，不悄悄绑到别的空间。
- 不使用 Computer Use。先确定当前业务项目的绝对目录，调用 `workbuddy_ensure_workspace({workspace})` 原生创建或复用该目录的真实执行会话；也可直接在 `send_task` 传该目录触发准备。已有会话由用户明确指定时，使用 `ensure_workspace({workspace,sessionId})` 选择并核对。不要求用户先开聊天或粘贴安装指令。登录和原生权限按实际需要处理。
- 各项目使用各自的目录和执行会话，不将桥接器源码目录或历史默认工作区当成业务目录。一个持久服务监督多个项目；切换选择只影响新任务，旧任务及返工继续使用原会话。多项目派工总是明确传 `workspace` 或 `sessionId`。
- **仅当本次主控会话里已有明确的 taskId/sessionId（上一轮留下或用户指定）时**才恢复它。主控新开会话、手上没有任何绑定上下文时，**禁止**用 `workbuddy_list_tasks` 去捞“最近的任务”来自动绑定——必须先按 SKILL.md 规则 4/5 问用户。已有任务 `working` 时继续等待，不因当时没有等待中的监听器而重启或重发。
- 无已知执行中任务的首次使用检查一次 `workbuddy_health`；需要选择项目时用 `workbuddy_list_workspaces`，不要随意取最新历史 ID。持久模式核对服务的 `workers` 及对应目录状态；`ready` / `online` 仍是 helper 等待语义，不能仅凭 false 判服务失效。记住 sessionId/workspace，之后不反复 health。断线不重派目标；创建结果不确定也不重复创建，核对已预留的真实会话 ID。
- 旧对话尚未加载新增工具时，可用完整项目的 `scripts/workbuddy-call.mjs` 调用同名工具（JSON 或 @参数文件）；其启动器加载本机 .env 并复用同一任务库。不要因工具未刷新退回要求用户手动开会话。

## Agent Hub 统一入口（v0.7.0，新任务优先）

- 新任务：`agent_hub_submit` → 保存 `hub-…` 编号 → `agent_hub_wait` → 核对真实结果 → `agent_hub_accept`，不合格用 `agent_hub_rework`。首次连接、无工具或需要其他项目调用时读本页“Agent Hub 连接细节”。
- 明确 `provider: workbuddy`；业务任务传真实项目的绝对目录 `workspace`，独立任务可省略，由平台自动分配目录。`provider` 不得静默改成别的值。
- 同一项目并行时，为不同主控对话固定不同的真实 WorkBuddy `sessionId`，每次提交同时传对应 `workspace` 和 `sessionId`。**省略 `sessionId` 会复用该项目当前选中的会话——主控新会话时禁止省略**，必须先问用户再显式传入，否则会误绑到最近会话。即使平台并发上限是 16，多个主控对话仍可能排在同一原生会话后。同一目录共享文件，需避免任务修改重叠。
- 已知 `hub-…` 编号始终用 Hub 恢复；已有 `workbuddy` taskId 按直连流程恢复。不把两套编号互换，也不因工具未加载或等待超时重复提交。新提交使用稳定的 `idempotencyKey`。
- `submitted` 仅表示已派工，`running` 才表示原生领取；`completed` 表示本轮执行结束且结果格式通过，仍需按 SKILL.md 独立验收。`cancel_requested` 不证明已停止，`uncertain` 不自动重发。只有确认原轮次结束后才返工。
- 保留平台编号及真实 `providerTaskId`、`attemptId`、`sessionId`、`runtimeSource`。Hub 验收通过 `agent_hub_accept` 保存具体 note/evidence；accept 只记录，不执行检查。

## 模型选择与绑定切换

- 新 Gateway 支持 `agent_hub_models({sessionId?})` / `workbuddy_list_models({sessionId?,detail:"brief"})`，返回实际可用模型 ID 和可选会话当前模型。不新增账号、凭据或自定义提供商。
- 指定本次任务模型：Hub 的 `agent_hub_submit` 或直连 `workbuddy_send_task` 传 `model:"实际模型ID"`；模型在该会话下一次原生唤醒时配置并读回核对，无效模型会阻塞并回报，不静默替换。用户指定模型时遵从用户，不擅自替换。
- 更换绑定：`agent_hub_workspaces` / `workbuddy_list_workspaces` 查看；`agent_hub_bind_workspace({workspace,sessionId?,model?})` 或 `workbuddy_ensure_workspace({workspace,sessionId?,model?})` 更换。原生核对模型成功后才替换；有排队或未闭合任务时先等待。更换绑定只影响后续派工，已派任务及返工仍用原会话。
- 工具未刷新时用完整项目的 `scripts/agent-hub-call.mjs` / `scripts/workbuddy-call.mjs`；模型列表可见不保证额度或本轮调用成功。

## 派工与监督要点

- 派工单按 SKILL.md 五块写清；调用 `workbuddy_send_task`，为任务保存稳定 taskId。排队受理不等于执行成功。
- 回报要求（可按需调整，写进任务）：使用本桌面会话自己的工具实际完成任务并自检；只修改授权范围，不改桥接器、配置或自行写记忆；回报状态、简短结果、真实成果路径、关键来源或测试证据、未解决问题和额外修改；大段日志及完整成果保留在文件中，不贴回。
- 监督用 `detail: brief`（旧工具无此字段则不要传），`workbuddy_wait` 约40–50秒有界等待。状态未变继续等待，不重复打印任务要求、读取成果、启动搜索或重发。未领取的 queued 连续约四次无变化时检查一次服务；working 长执行不因短时无消息冒充失败。
- 状态语义：`queued` 等领取；`working` 执行中不重叠返工；`needs_review` 等待核对；`blocked/failed/cancelled` 按原因处理不报成功。`reportTruncated: true` 且截断影响判断时按需看完整回报。
- 批次结束不无限保活：WorkBuddy 回报后运行一次 `claim --wait-seconds 0`，空队列就结束回复，后续任务和返工由服务按需唤醒。

## Agent Hub 连接细节

- 定位完整项目：包含 `bin/agent-hub`、`bin/agent-hub-mcp`、`dist/platform/client.js`、`package.json`。独立 Skill ZIP 只有指令，不含服务或本机连接信息。平台只监听回环，默认 `http://127.0.0.1:18492/`。
- 在项目目录运行 `./bin/agent-hub status`；未安装时按 `docs/AGENT_HUB.md` 构建与安装，保留已有 `.env`、任务记录、WorkBuddy 服务及默认绑定。平台与 WorkBuddy 唤醒服务是两个进程；Hub 在线不证明 WorkBuddy 已登录或额度可用。
- 宿主已注册 `agent-hub` MCP 时直接用；工具未进入当前对话时可运行：
  ```sh
  node /absolute/agent-hub/scripts/agent-hub-call.mjs agent_hub_providers '{}'
  node /absolute/agent-hub/scripts/agent-hub-call.mjs agent_hub_submit @request.json
  node /absolute/agent-hub/scripts/agent-hub-call.mjs agent_hub_wait '{"id":"hub-…","seconds":45}'
  ```
- `agent_hub_submit` 示例：
  ```json
  { "provider": "workbuddy", "workspace": "/absolute/business-project", "task": "读取本目录输入，完成明确目标；写清授权范围和验收标准", "output": "json", "constraints": ["只修改授权业务文件，不改平台、配置或写记忆"], "idempotencyKey": "business-project:stable-job-id", "timeoutSeconds": 1800 }
  ```
- 结果：completed 检查 `result.text/json/artifacts` 实际内容，对应 `runtimeSource` 必须是 `desktop_queue`；不合格用 `agent_hub_rework({id,feedback})`；验收通过用 `agent_hub_accept({id,note,evidence})`。平台仍不支持积分余额与逐任务扣费、完整工具轨迹、多账号或公网访问。

## 首次连接（旧版兼容）

- 定位用户本机完整 Gateway 项目（含 `package.json`、`src/`、`bin/` 和本 Skill），不要猜用户路径。新用户需下载完整项目；独立 ZIP 不含 Gateway。
- Gateway 目前适用于 macOS，需在目标机器上实测桌面安装、运行中派工、重开与同会话返工；登录恢复及系统重启等场景按需自行验证。确认 WorkBuddy 已登录、Node.js ≥22.13.0（推荐 24 LTS）、npm 可用。
- 在项目目录核对 README 和本地配置后执行 `npm ci`、`npm run build`、`npm test`、`npm run skill:install`；从 `.env.example` 创建缺失的 `.env`，保留已有配置和任务库。队列主路线需 `WORKBUDDY_BACKEND=desktop-queue`。不要读取登录 token 或 Cookie 绕过连接，不要公开本机 `.env`。
- （仅 Codex 路线，且仅当走旧 workbuddy MCP 时）用 `codex mcp get workbuddy` 核对注册；缺失时在项目目录运行 `codex mcp add workbuddy -- "$PROJECT_DIR/bin/workbuddy-gateway"`。其他主控 agent 按各自平台的 MCP 注册方式指向同一个网关，或直接用 Agent Hub 的 HTTP/SDK/CLI；不要照抄 Codex 命令。更新注册后需重新加载 MCP 或新开对话，`detail: brief` 才生效。
- 持久服务（可选）：`workbuddy_prepare_worker({sessionId, persistent: true})` 生成指令，由用户在真实 WorkBuddy 会话中一次粘贴安装用户级 LaunchAgent；`bin/workbuddy-service status` 检查，`uninstall` 在用户要求时移除。服务不读登录凭据、不改 `app.asar`，电脑关机或用户登出时不能执行，升级 WorkBuddy 后核对兼容性。临时监听默认连续四次空等（约50秒）后结束，不安装持久服务。
- 后端为旧 `api`/`gateway`/`cli` 或不适配版本时如实说明路线差异，不把隐藏执行器当桌面 WorkBuddy。回报来源有疑点时只读定位原生工具记录，不把含凭证的原始命令或完整聊天记录放进上下文。

## 真实边界

- 一个 WorkBuddy 回复里可以领取初稿、返工和结束通知；多个队列任务不一定显示为多个聊天气泡。应核对轮次和工具证据，而不是数气泡。
- helper 校验桌面进程来源、原生会话注册和每轮领取凭证；声明的 sessionId 仍需与真实对话核对，不是会话级加密认证。主控对成果目录仍有写权限，不能宣称物理隔离或不可伪造。
- Gateway 不自动采集全部工具轨迹；原生能力由 WorkBuddy 提供，不用独立 CLI、隐藏模型或主控代做来冒充桌面执行。

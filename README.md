# agent-n（agentxiezuo）

> **一个 agent 指挥另一个 agent** —— 主控负责拆解、决策、验收；执行端负责搜文件、改代码、编译、测试。

`agent-n` 是一个**跨 agent 通用**的 Skill（技能说明书），不是某个产品的专属插件。它把「主控 / 执行端」的职责写成硬边界，让任何一个能读 Agent Skills 的 agent 都能按同一套协议派活给别人、独立验收成果。

- 主控（Orchestrator）：拆解需求、定方案、做设计决策、设验收标准、独立验收、决定返工。
- 执行端（Executor）：在授权范围内搜文件、改代码、编译、测试，回报真实成果与证据。
- 谁越界都按不合格处理：主控下场干活、执行端自定方案，都返工。

## 核心能力

1. **统一入口**：`$agent-n @agent 任务`，一个斜杠命令 + 参数指定执行端（`@workbuddy` / `@codex` / `@claude` / `@agy` 或自定义）。
2. **项目空间与会话绑定**：派工前先查目标 agent 有没有同一工作项目空间，有则复用、无则新建；没有绑定会话时先问用户，不擅自新建、不猜会话 ID。
3. **派工单五要素**：目标 / 背景 / 约束 / 交付物 / 验收标准，一次写清；并要求执行端按固定格式回报。
4. **多 agent 协作**：可把一个需求拆成互不重叠的几块分给不同执行端，主控汇总；同一文件不让两个执行端同时改。
5. **独立验收与返工**：执行结束 ≠ 验收通过，主控必须读真实成果；不合格沿用原会话返工。
6. **可插拔适配器**：新 agent 按「发现能力 → 建会话 → 派工 → 观察 → 验收 → 清理」六步接入，验证通过才写入适配器表。
7. **记忆沉淀**：验收闭环后把用户偏好、路由效果、适配坑追加到 `learnings.md`，下次派工前读取应用。

## 一键安装

一条命令，自动下载脱敏版 skill 并安装到你机器上所有支持 Agent Skills 的 agent（WorkBuddy / Codex / Claude Code / agy）：

```bash
curl -fsSL https://raw.githubusercontent.com/jdyebdk827/agent-n/main/install.sh | bash
```

安装脚本先把文件放到统一源 `~/.agent-n/skill`，再安装到各 agent 的技能目录：Codex / Claude Code 用软链指向统一源（**只维护一份**）；**WorkBuddy 和 Antigravity(agy) 的扫描器不跟随软链，改用实体目录复制**（实测）。agy 会同时装到它认的两个官方目录：`~/.gemini/antigravity-cli/skills/`（CLI 用户技能）和 `~/.gemini/config/skills/`（跨界面全局）。脚本是幂等的，重复运行安全。

> **注意**：WorkBuddy 当前运行的会话不会自动扫描到新装的 skill。装完后请**新开一个对话窗口**（或重启 WorkBuddy），再输入 `/agent-n`，否则会显示"无匹配结果"。

### 只装到指定 agent

```bash
curl -fsSL https://raw.githubusercontent.com/jdyebdk827/agent-n/main/install.sh | bash -s -- --agents workbuddy,codex
# 可选值：workbuddy,codex,claude,agy（逗号分隔）
```

### 自定义技能根目录

```bash
curl -fsSL https://raw.githubusercontent.com/jdyebdk827/agent-n/main/install.sh | bash -s -- --dir /path/to/your/skills
```

### 卸载

```bash
curl -fsSL https://raw.githubusercontent.com/jdyebdk827/agent-n/main/install.sh | bash -s -- --uninstall
```

> 卸载只会移除软链和统一源 `~/.agent-n`。WorkBuddy / agy 装的是实体目录，为避免误删你改过的内容，脚本不会自动删除——需要的话手动删这几个目录里的 `agent-n/`：`~/.workbuddy/skills/`、`~/.gemini/antigravity-cli/skills/`、`~/.gemini/config/skills/`。

### 离线 / 受限网络安装（--local-src）

如果所在环境无法访问 raw.githubusercontent.com，可先获取仓库，再用本地源安装：

```bash
git clone https://github.com/jdyebdk827/agent-n.git
bash agent-n/install.sh --local-src agent-n
# 或：bash /path/to/install.sh --local-src /path/to/agent-n-repo
```

### 从源码手动安装

```bash
git clone https://github.com/jdyebdk827/agent-n.git
cp -R agent-n/agent-n ~/.workbuddy/skills/          # WorkBuddy
cp -R agent-n/agent-n ~/.codex/skills/               # Codex
mkdir -p ~/.claude/skills && cp -R agent-n/agent-n ~/.claude/skills/   # Claude Code
```

## 使用方法

在支持 Agent Skills 的 agent 对话里，输入斜杠命令唤起，并在参数里写明目标 agent：

```
$agent-n @codex 重构登录模块的错误处理，只改 src/auth/ 下的文件
$agent-n @workbuddy 整理这份需求文档并输出验收清单
$agent-n @claude 给支付模块补单元测试，覆盖边界条件
$agent-n @codex @claude 协作完成这个需求：A 块改前端、B 块改后端
```

- **`@agent` 必填**：不写时主控会先问你指定谁；你说「自动」才由主控建议并说明理由。
- **唤起名必须是 `$agent-n`**（全小写）。书写 `$agent-N` 也指本 Skill，但平台普遍要求 skill 名全小写，实际请用小写形式。
- 一次调用 = 一个完整闭环：主控拆解 → 查项目空间与会话 → 派工 → 观察 → 独立验收 → 返工或接受 → 交付。**不接受只派不验**。

### 前置条件（按需）

- `@codex` / `@claude` / `@agy` 走 Agent Hub 时：需要安装 [someonegg/agent_hub](https://github.com/someonegg/agent_hub)（提供 `ahub-cli` 与 `agent-hub`）与 `tmux`，并先启动 Hub 服务（`agent-hub` 后台常驻，默认 `127.0.0.1:4173`）。否则会 `ECONNREFUSED`。`@codex` 除 Agent Hub 外，也支持可选的 Codex 桌面端 MCP 桥接（派到可见桌面窗口，需用户完成时通知主控验收），多通道按适配器优先级选用。
- `@workbuddy` 走桌面 WorkBuddy 的 Agent Hub / workbuddy MCP。
- 没装调度层时可直连 CLI（`codex exec` / `claude -p` 等），但没有会话管理，能力有限。
- 无论哪条路，职责边界、项目空间规则、验收标准都不变。

## 项目结构

```
agent-n/
├── SKILL.md                    # 主协议：角色边界、入口、派工、协作、验收、记忆
├── agents/
│   └── openai.yaml             # Codex 平台的展示名与默认提示词（其他 agent 不读）
├── references/
│   ├── workbuddy.md            # 桌面 WorkBuddy 适配器
│   ├── multi-cli.md            # Codex/Claude/agy 多 CLI 适配器（含 Agent Hub 用法）
│   └── learnings.md            # 习惯与路由记忆（用后追加）
└── _user_meta.json             # 技能元信息
```

## 设计原则

- **协议与后端解耦**：SKILL.md 只定义主控/执行端协议和斜杠命令，具体 agent 靠适配器接入。
- **不重造调度器**：会话管理复用上游 Agent Hub，Skill 只负责协议与流程。
- **诚实标注限制**：没装的组件、没验证的能力如实说明，不宣称「一键调度所有 agent」。
- **可验证才声明支持**：新 agent 必须六步验证通过才进适配器表。

## License

MIT

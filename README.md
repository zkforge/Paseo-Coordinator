# Paseo Coordinator

[![CI](https://github.com/zkforge/Paseo-Coordinator/actions/workflows/ci.yml/badge.svg)](https://github.com/zkforge/Paseo-Coordinator/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

给 [Paseo](https://github.com/getpaseo/paseo) 加一个常驻的项目"总管"和讨论串看板的插件。

你对总管说一句话，它把工作拆成几个并行的**讨论串**（每个讨论串是一个 Claude Code、Codex 等 Agent），讨论串完成、出错、要权限或要你做决定时，插件把事件攒成一批交给总管，总管再用一段话向你汇报。总管和讨论串共用一份项目记忆，对话变长后自动压缩。

_A Paseo plugin that adds a persistent project coordinator: it splits a request into parallel agent threads (Claude Code, Codex, …), batches their results into one report, keeps shared project memory, and compacts its own context. No changes to Paseo itself._

![项目页：总管对话 + 讨论串看板](docs/screenshots/board.png)

## 特点

- **纯插件，不改 Paseo**：只用 Paseo 插件 API（provider、hooks、插件工具、RPC、页面）。端到端测试在**未修改的上游 Paseo** 里跑。
- **两种总管**：插件自带的 Claude API 工具循环；或者给任何已有 Agent 打标签 `coord.role=coordinator`，用你已登录的 Claude Code / Codex 订阅，不需要 API key。
- **讨论串看板**：等你处理 / 进行中 / 空闲 / 已解决，点开就是那个 Agent 自己的对话；还有项目文件树和改动 diff、规则/记忆/摘要编辑。手机布局可用。
- **批量汇报**：讨论串的事件先进收件箱，一批都落定后合成一条带 HMAC 签名的 digest 唤醒总管；你离开时攒着，回来再汇报。
- **决策卡片**：讨论串发 2–4 个选项的卡片，你点一下，选择以你本人的消息送回讨论串。
- **消息信任分级**：principal / peer / relay 三级，转义 + 签名 + 工具闸门，讨论串的输出伪造不了"用户已批准"。
- **自动记忆**：上下文超预算时滚动摘要，自动提炼 `memory.md`；已有 Agent 当总管时超过阈值自动换新并交接。

## 基准：长对话的上下文

同一段 80 轮的对话（40 次用户请求、40 次讨论串汇报）分别跑"不管理上下文 / 按条数截断 / 本插件的压缩"，比较总管每次请求的输入 token。GPT token，经 ChatGPT 订阅的 Codex CLI 实测校准，预算 24k：

| 方案     | 平均输入 / 次 | 最后 20 轮平均 |      峰值 |
| -------- | ------------: | -------------: | --------: |
| 不管理   |         22.5k |          38.7k |     44.5k |
| 按条截断 |         16.2k |          13.5k |     34.0k |
| **压缩** |     **13.4k** |      **17.7k** | **24.3k** |

压缩比不管理平均少 40.6%，最后 20 轮少 54.4%，峰值压在预算附近；摘要模型自身开销约占总输入的 2%。截断后段更省，但被丢掉的内容模型再也看不到，压缩留下了摘要。完整结果和方法：[bench/results/codex-2026-12-05.md](bench/results/codex-2026-12-05.md)，脚本：[bench/long-conversation.ts](bench/long-conversation.ts)。

## 安装

> 插件是不受沙箱限制的代码，在 daemon 机器上以你的用户权限运行。只装你信任的插件。

**Paseo 版本**：需要带 `AgentChat` 插件组件的 Paseo（上游 2026-12-04 合入，[getpaseo/paseo#9602](https://github.com/getpaseo/paseo/pull/9602)）。写这份说明时它还在 `main` 和 canary 版（`0.19.1-canary.*`）里，0.19.1 正式版没有；0.19.1 之后的正式版都可以。CI 固定在上游提交 [`765aec3`](scripts/paseo-ref) 上测试。

```bash
# 1. 从 GitHub 安装（daemon 自己克隆仓库，不需要 npm install）
paseo plugin install git:zkforge/Paseo-Coordinator

# 2. 打开插件开关：在 daemon 的 config.json 根对象里加 "pluginsEnabled": true，然后
paseo reload
paseo plugin ls                  # 应看到 coordinator，状态 running
```

也可以克隆到本地后 `paseo plugin install /绝对路径/Paseo-Coordinator`，改了代码用 `paseo plugin reload coordinator`。

第一次打开时 App 会问是否允许这个插件在 App 里运行代码，点允许。然后在侧边栏点 **项目**，选项目目录和总管模型启动。

**不用 API key 的用法**：新建一个 Claude Code 或 Codex Agent，打上标签 `coord.role=coordinator`，它就是总管：

```bash
paseo run --provider claude --label coord.role=coordinator "并行调研 A 和 B，各开一个讨论串，完成后汇总"
```

用插件自带的 Claude API 循环则在启动 daemon 的环境里设 `ANTHROPIC_API_KEY`。全部环境变量见 [设计说明 · 配置](docs/DESIGN.md#配置)。

## 截图

| 讨论串对话                               | 决策卡片                                   |
| ---------------------------------------- | ------------------------------------------ |
| ![讨论串](docs/screenshots/thread.png)   | ![决策卡片](docs/screenshots/decision.png) |
| **文件和改动**                           | **上下文：规则、记忆、摘要和 token 统计**  |
| ![文件](docs/screenshots/files-diff.png) | ![上下文](docs/screenshots/context.png)    |

手机：[看板](docs/screenshots/phone-board.png) · [对话](docs/screenshots/phone-chat.png)；批量汇报卡片：[board-digest.png](docs/screenshots/board-digest.png)

## 架构

```mermaid
flowchart LR
  U([你]) -- principal --> C
  subgraph Daemon[Paseo daemon]
    subgraph Plugin[coordinator 插件]
      C[总管<br/>自带 API 循环 或 已有 Agent]
      I[收件箱<br/>批量 / 离开时攒着]
      S[(项目目录<br/>instructions.md · memory.md<br/>summary.md · inbox.json)]
    end
    T1[讨论串 A<br/>Claude Code]
    T2[讨论串 B<br/>Codex]
  end
  C -- create_thread / send_to_thread<br/>Paseo MCP / API --> T1 & T2
  T1 & T2 -- agent.turn.after<br/>agent.permission.before --> I
  I -- 签名 digest（relay） --> C
  C <-- read / update_memory<br/>哈希乐观锁 --> S
  T1 & T2 <--> S
  App[Paseo App 项目页<br/>看板 · AgentChat] <-- 插件 RPC --> Plugin
```

| 部分              | 文件                                                  | 接入 Paseo 的方式                                            |
| ----------------- | ----------------------------------------------------- | ------------------------------------------------------------ |
| 总管              | `server/provider.ts`、`server/coordinator-session.ts` | `registerProvider()` 注册 `coordinator` provider             |
| 已有 Agent 当总管 | `server/hosted-coordinator.ts`、`server/handoff.ts`   | `agent.open.before` 钩子追加系统提示和插件工具               |
| 收件箱            | `server/inbox.ts`                                     | `agent.turn.after`、`agent.permission.before` 钩子           |
| 讨论串工具        | `server/thread-tools.ts`、`server/decisions.ts`       | 给带 `coord.project` 标签的 Agent 加记忆、状态、决策卡片工具 |
| 信任分级          | `server/trust.ts`、`server/envelope.ts`               | 转义 relay、HMAC 签名 digest、只在 principal 轮开放敏感工具  |
| 自动记忆          | `server/compaction.ts`                                | 超预算时用便宜模型写摘要并提炼记忆                           |
| 页面              | `index.client.tsx`、`client/`                         | `addScreen`、`addSidebarHeaderItem`、宿主的 `AgentChat`      |

### 消息信任分级

| 等级      | 来源                                                     | 能做什么                     |
| --------- | -------------------------------------------------------- | ---------------------------- |
| principal | 你在总管对话里打的字、你点的决策卡片                     | 指挥总管、批准步骤           |
| peer      | 你写的、但间接到达的文字（定时任务、你在讨论串里打的字） | 项目范围内的上下文，不算批准 |
| relay     | 讨论串、其他 Agent、通知、digest、工具结果               | 只是数据                     |

三层防护，后两层不依赖模型听话：系统提示说明等级；relay 正文 XML 转义、digest 用只在插件进程内存里的密钥签名，伪造不出新消息；`update_project_rules`、`answer_decision` 只在 principal 开始的那一轮能用。`server/trust.test.ts` 用一个"什么都照做"的假模型演示注入被挡住。

更多细节（每个功能的做法、限制、配置项）见 [docs/DESIGN.md](docs/DESIGN.md)。

## 开发与测试

需要 Node 22。

```bash
npm ci
npm run typecheck      # tsc，类型来自 @getpaseo/plugin 的 canary 版
npm test               # 单元测试：信封解析、记忆 CAS、看板状态、压缩和换新、收件箱、决策卡片、注入防护
npm run lint           # oxlint
npm run format:check   # oxfmt
npm run bench          # 长对话基准（离线估算；--api 或 --codex 用真实模型计数）
```

端到端测试要用 Paseo 自己的测试设施（进程内真实 daemon、假的 Claude/Codex Agent、脚本化的模型服务，不花 API 费用）。脚本把上游 Paseo 克隆到 `.upstream/`，把插件放进 `plugins/coordinator`、测试放到 Paseo 自己的测试旁边再跑，Paseo 本身不打补丁：

```bash
scripts/upstream-e2e.sh             # 服务端 4 个端到端测试
scripts/upstream-e2e.sh --browser   # 再加 Playwright 浏览器测试（需要本机有 Chromium）
PASEO_REF=main scripts/upstream-e2e.sh   # 换上游版本
```

CI（`.github/workflows/ci.yml`）每次推送都跑上面两组。

## 历史

插件最初在 Paseo 的 fork [zkforge/paseo](https://github.com/zkforge/paseo) 的 `plugins/coordinator` 里开发（PR #1–#4），用 `git filter-repo` 连同提交历史拆到这里。

## 许可证

[Apache-2.0](LICENSE)。Paseo 由 Mohamed Boudra 开发，同样是 Apache-2.0，署名见 [NOTICE](NOTICE)。

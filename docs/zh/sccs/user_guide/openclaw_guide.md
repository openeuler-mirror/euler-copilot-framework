# OpenClaw 插件使用指南

## 概述

`sccs-context` 是 SCCS 面向 OpenClaw agent 框架的插件（TypeScript 移植版）。它把超大工具结果改写为 `[REF_ID: ...]` 摘要占位符，并注册 `fetch_original_data` 工具供模型按需恢复原文，全程不修改 OpenClaw 源码。

- **压缩点**：`agentToolResultMiddleware` 中间件把超过阈值的工具结果改写为 `[REF_ID: <md5>] (Summary: ...)`，原文以 `ctx:<hash>` 为键写入存储后端（memory / fs / redis），带 TTL。
- **恢复点**：`fetch_original_data` 工具把 REF_ID 解析回原文，返回 `{ items, missing_ref_ids }`。
- **循环保护**：`fetch_original_data` 始终在受保护工具集中，其结果与已含 REF_ID 的内容不会被再次压缩。

## 安装要求

> - OpenClaw 2026.8.1 或更高版本（插件要求 `pluginApi >= 2026.8.1`）。
> - 插件通过 `plugins.load.paths` 源码加载，无需预构建。
> - `fetch_original_data` 需通过 `tools.alsoAllow` 放行后才会送达模型。

## 接入三步（零补丁）

接入不修改任何 OpenClaw 源码：**① 写配置 → ② 跑 `agent --local` → ③ 验证**。

### 步骤一：编写配置文件

在 OpenClaw 配置文件中登记插件目录并启用 `sccs-context` 条目：

```json
{
  "tools": {
    "profile": "coding",
    "alsoAllow": ["fetch_original_data"]
  },
  "plugins": {
    "load": {
      "paths": ["/opt/sccs/openclaw_plugin"]
    },
    "entries": {
      "sccs-context": {
        "enabled": true,
        "hooks": { "allowConversationAccess": true },
        "config": {
          "enabled": true,
          "threshold": 3000,
          "summaryMaxChars": 600,
          "storageBackend": "memory",
          "ttlSeconds": 86400,
          "useSmartSummary": true,
          "logLevel": "info"
        }
      }
    }
  }
}
```

> **说明**
>
> `tools.alsoAllow: ["fetch_original_data"]` 是精确工具名放行，只放行 SCCS 工具，不会把其他 bundled 插件工具也带进来。

### 步骤二：运行 agent

```bash
node <openclaw 路径>/openclaw.mjs agent --local \
  --session-key "agent:main:my-task" \
  --message-file <prompt.md> \
  --model <model-id> \
  --json
```

> **注意**
>
> 压缩中间件与全局钩子依赖 `--local` 触发的插件注册表激活。正确形态是 `openclaw agent --local <prompt>`；`agent exec` 是另一条无 preload 的路径，混写会导致压缩静默失效。插件工具（如 `fetch_original_data`）的送达是配置驱动的，与 `--local` 无关。

### 步骤三：验证生效

观察运行日志（stderr），看到以下关键行即说明压缩链路正常：

```text
[plugins] [sccs] compressed exec result: 4901 -> 779 chars     <- 压缩触发（INFO 级，默认可见）
```

取回链路可用探针验证：构造一个"答案只在完整原文末尾"的问题，模型调用 `fetch_original_data` 后答对即为恢复正常。

## 配置项

- 表 1 sccs-context 插件配置项

| 配置项 | 类型 | 默认值 | 说明 |
| ------ | ---- | ------ | ---- |
| enabled | boolean | true | 总开关，false 时中间件与恢复工具不生效 |
| threshold | integer | 3000 | 工具结果超过该字符数才压缩 |
| summaryMaxChars | integer | 500 | 摘要长度上限（字符），取值 10~2000 |
| storageBackend | string | memory | 存储后端：memory / fs / redis |
| storageDir | string | sccs-storage | fs 后端使用的目录，相对路径相对插件根目录解析 |
| redisUrl | string | redis://localhost | redis 后端连接地址 |
| ttlSeconds | integer | 86400 | 原文保留时长（秒） |
| matcher | string[] | [] | 压缩工具名白名单，空表示全部（fetch_original_data 始终除外） |
| useSmartSummary | boolean | true | 启用结构化摘要；关闭则为普通截断 |
| logLevel | string | info | 插件日志级别：debug / info / warning / error / none |

> **说明**
>
> `fetch_original_data` 无论 matcher 如何配置，始终不会被压缩。redis 后端依赖可选的 ioredis 包，代码已支持但未经过实测；已验证后端为 memory 与 fs。

## 存储后端选择

- **memory**：进程内 Map，默认值，适合单进程任务。
- **fs**：JSON 文件落盘，进程重启可恢复，适合单机持久化，通过 `storageDir` 指定目录。
- **redis**：跨进程共享，通过 `redisUrl` 指定连接地址。

各后端详细约束与选型建议见[存储后端使用指南](./storage_guide.md)。

## Python bridge 服务（可选）

Python SDK 提供独立的 HTTP bridge 服务（`sccs-openclaw`），可用 Python 侧存储后端为 OpenClaw 提供 compress / fetch 能力：

```bash
sccs-openclaw --host 127.0.0.1 --port 8123 \
  --summary-max-chars 300 --ttl-seconds 86400
```

- 表 2 bridge 服务接口

| 接口 | 方法 | 请求体 | 返回 |
| ---- | ---- | ------ | ---- |
| /health | GET | - | `{"status": "ok"}` |
| /compress | POST | `{"content": "...", "summary_max_chars": 300, "ttl_seconds": 86400}` | `{"ref_id": "...", "summary": "..."}` |
| /fetch | POST | `{"ref_ids": ["..."]}` | `{"items": [{"ref_id": "...", "content": "..."}]}` |

## 跨平台部署说明

接入机制（`agent --local` + 配置）跨平台一致，环境层差异如表 3 所示。

- 表 3 Windows 与 Linux 部署差异

| 部署项 | Windows | Linux |
| ------ | ------- | ----- |
| node_modules | Windows 下编译安装 | 需删除后重新 `npm install && npm run build`，不可跨平台复制 |
| OpenClaw 配置目录 | `~/.openclaw-dev/` | `~/.openclaw/` |
| 文件编码 | 需注意 GBK / CRLF 问题 | 系统默认 UTF-8 / LF，无此问题 |

## 插件开发与测试

```bash
cd openclaw_plugin
npm install
npm test           # vitest 单元测试
npm run typecheck  # tsc --noEmit 类型检查
npm run build      # 构建 dist/
```

> **说明**
>
> 设置 `OPENCLAW_DIST=<openclaw-main 的 dist 路径>` 后 `npm test` 会额外运行基于真实 OpenClaw 中间件 runner 的集成测试；未设置时自动跳过，只运行核心测试套件。

## 总结

通过"配置 + `agent --local`"即可零补丁接入 SCCS。接入后大工具输出只在需要时回读一次，不常驻后续每轮 prompt，可显著降低 token 与上下文开销。更多调优与排障信息见[常见问题](./faq.md)。

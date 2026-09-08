# 快速入门

本章节介绍 SCCS 的核心概念、工作机制与最小可运行示例，帮助您快速上手。

## 核心概念

- 表 1 SCCS 核心概念

| 概念 | 说明 |
| ---- | ---- |
| 工具输出 | Agent 调用工具（代码搜索、文件读取、测试命令等）产生的结果内容，是 SCCS 的压缩对象 |
| 压缩阈值（compress_threshold） | 超过该字符数的工具输出才会被卸载，默认 3000 字符 |
| REF_ID | 原文的内容摘要（MD5，32 位十六进制），在消息中以 `[REF_ID: <md5>]` 形式出现 |
| 摘要（Summary） | 由确定性规则算法生成的结构化短摘要，不消耗额外 LLM token |
| fetch_original_data | 恢复工具。模型判断摘要不足时按 REF_ID 取回原文 |
| 循环保护 | fetch_original_data 的返回结果和已含 REF_ID 的内容不会被再次压缩，避免"压缩-取回-再压缩"循环 |
| TTL | 原文在存储后端的保留时长，默认 86400 秒（1 天） |
| Storage 后端 | 原文的存放位置，支持内存 / 文件 / Redis / UBS Memory |

## 工作机制

SCCS 只压缩工具类消息（OpenAI 风格 `role=tool` 消息、LangChain `ToolMessage` 等），普通 system / user / assistant 文本不会因长度大而被无条件卸载。压缩触发后的流程如图 1 所示。

- 图 1 SCCS 压缩与恢复流程

```text
1. 对原文计算内容哈希（MD5，非安全用途，FIPS 兼容）
2. 使用 ctx:<hash> 作为 Storage 键
3. 原文写入存储后端（TTL 默认 86400 秒）
4. 非 LLM 的规则算法生成短摘要
5. 消息内容替换为 摘要 + [REF_ID: <md5>] + 恢复说明
6. 在模型工具列表中注册 fetch_original_data
```

模型侧看到的消息形如：

```text
[REF_ID: 0123456789abcdef0123456789abcdef] (Summary: ...)
```

需要原文时，模型调用：

```json
{
  "name": "fetch_original_data",
  "arguments": {
    "ref_ids": ["0123456789abcdef0123456789abcdef"]
  }
}
```

工具返回：

```json
{
  "items": [
    { "ref_id": "0123456789abcdef0123456789abcdef", "content": "完整原文" }
  ],
  "missing_ref_ids": []
}
```

> **说明**
>
> 恢复工具的返回结果会被标记为受保护内容，下一轮不会立即再次卸载。

## 最小示例（不调用真实模型）

下面的示例只验证"大工具结果被替换并能恢复"，不需要任何模型 API：

**步骤1** 编写示例脚本：

```python
import re

from sccs.core.compression_core import CompressionCore
from sccs.core.context_middleware import ContextMiddleware
from sccs.core.storage import InMemoryStorage

storage = InMemoryStorage()
middleware = ContextMiddleware(storage=storage, compress_threshold=1000, summary_max_chars=200)
core = CompressionCore(middleware)

original = "pytest failure line\n" * 500
messages = [
    {"role": "system", "content": "You are a coding agent."},
    {"role": "assistant", "content": ""},
    {"role": "tool", "content": original},
    {"role": "user", "content": "Continue debugging."},
]

compressed = core.compress_and_inject(messages)
print(compressed[2]["content"])  # 已被 [REF_ID: ...] + 摘要 替换

ref_id = re.search(r"\[REF_ID: ([a-f0-9]{32})\]", compressed[2]["content"]).group(1)
restored = core.resolve_references([ref_id])
assert restored["items"][0]["content"] == original
print("restore ok")
```

**步骤2** 运行脚本，看到 `[REF_ID: ...] (Summary: ...)` 与 `restore ok` 即链路正常。

## 接入 Agent 框架（三行代码）

以 OpenAI SDK 为例，全局安装 hook 后，当前进程的 Chat Completions 调用自动具备压缩与恢复能力：

```python
from sccs.adapters import openai_install
from sccs.core.config import SccsConfig
from sccs.core.storage import RedisStorage

storage = RedisStorage.from_url("redis://127.0.0.1:6379/0", decode_responses=True)
openai_install(config=SccsConfig(storage=storage, compress_threshold=3000))
```

> **注意**
>
> 同一进程中不要重复安装不同配置的全局 hook。其他框架（LiteLLM、SWE-agent、InfiAgent、LangChain、LangGraph、OpenClaw）的接入方式见[Agent 框架接入指南](./framework_guide.md)。

## 配置说明

Python SDK 通过 `SccsConfig` 统一配置，字段如表 2 所示。

- 表 2 SccsConfig 字段说明

| 字段 | 类型 | 默认值 | 说明 |
| ---- | ---- | ------ | ---- |
| storage | Storage | InMemoryStorage | 存储后端实例，见[存储后端使用指南](./storage_guide.md) |
| compress_threshold | int | 3000 | 压缩阈值（字符数），None 表示使用内部默认 |
| summary_max_chars | int | None | 摘要长度上限（字符数），None 表示使用内部默认 |
| enable_smart_summary | bool | None | 是否启用结构化摘要（关闭则为普通截断），None 表示使用内部默认 |
| ttl_seconds | int | 86400 | 原文保留时长（秒） |
| log_level | LogLevel | INFO | 日志级别 |

也支持用字符串直接选择后端：

```python
from sccs.core.config import SccsConfig

cfg = SccsConfig.from_backend("memory")                          # 内存（默认）
cfg = SccsConfig.from_backend("fs:./sccs-cache", ttl_seconds=3600)  # 文件后端
cfg = SccsConfig.from_backend("redis://127.0.0.1:6379/0")         # Redis 后端
```

## 验证要点

接入后建议按以下流程验证 SCCS 生效：

1. 构造一个会产生大工具输出的 Agent 任务。
2. 设置较低阈值（如 `compress_threshold=1000`）便于触发。
3. 执行任务，检查模型输入中的大工具结果是否被替换为 `[REF_ID: ...]`。
4. 检查存储后端是否写入 `ctx:<ref_id>` 键。
5. 让模型调用 `fetch_original_data`，确认返回完整原文。
6. 确认任务结果质量未因压缩下降（SWE-bench / DA-Bench 等验收方法见源码仓库 `python_sdk/docs/test/` 下的验收手册）。

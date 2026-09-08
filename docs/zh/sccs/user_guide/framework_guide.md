# Agent 框架接入指南

本章节介绍如何将 SCCS 接入各类 Agent 框架。SCCS 的接入层只负责消息适配与工具注册，不绑定具体存储后端；内存、文件、Redis、UBS Memory 后端均通过 `SccsConfig.storage` 注入，见[存储后端使用指南](./storage_guide.md)。

## 接入方式总览

- 表 1 SCCS 支持的框架与接入方式

| 框架 | 接入方式 | 当前行为 |
| ---- | -------- | -------- |
| OpenAI Python SDK | 全局 hook（`openai_install`） | 压缩请求消息、注入 fetch 工具、处理同步恢复循环 |
| LiteLLM | 全局 hook（`litellm_install`） | 非流式支持恢复循环；流式请求由外部 Agent 执行 fetch |
| SWE-agent | 模型包装器（`get_model()` 工厂接入） | 处理代码搜索、命令和测试观察结果 |
| mini-swe-agent | 模型包装器（`LitellmModelWithCompression`） | 处理代码搜索、命令和测试观察结果 |
| InfiAgent | ReAct prompt 与 action hook（`infiagent_install`） | 只缩减模型 scratchpad，不修改原始 observation |
| LangChain | ChatModel wrapper（`langchain_wrap_chat_model`） | 转换 BaseMessage 并在模型调用前压缩 |
| LangGraph | pre-model hook 或一站式 helper | 使用压缩后的 llm_input_messages，保留原 graph state |

## 接入 OpenAI SDK

通过全局 hook 安装，会修改当前进程中的 OpenAI Chat Completions 方法：

```python
from sccs.adapters import openai_install
from sccs.core.config import SccsConfig

openai_install(
    config=SccsConfig(
        compress_threshold=3000,
        storage=storage,
    )
)
```

> **注意**
>
> 不要在同一进程中重复安装不同配置的全局 hook；OpenAI 与 LiteLLM 接入均为进程级 monkey patch，多实例与并发场景需先评估。

卸载 hook：

```python
from sccs.adapters import openai_uninstall

openai_uninstall()
```

## 接入 LiteLLM

```python
from sccs.adapters import litellm_install

litellm_install(config=config)
```

> **说明**
>
> LiteLLM 适配器只在原请求已经提供工具能力时压缩，因为没有工具能力的模型无法调用 `fetch_original_data` 恢复原文。

## 接入 SWE-agent

SWE-agent 通过 `get_model()` 工厂接入 SCCS 的包装模型 `LiteLLMModelWithCompression`，不修改 SWE-agent 主循环。接入涉及两处小改动：

1. 在 `sweagent/agent/models.py` 的 `GenericAPIModelConfig` 中增加 `enable_compression` / `compress_threshold` / `summary_max_chars` 三个配置字段。
2. 在 `get_model()` 末尾增加分支：当 `enable_compression=True` 时返回 `LiteLLMModelWithCompression`（从 `sccs.adapters.swe_adapter` 导入）。

随后在 SWE-agent 的模型配置 YAML 中启用：

```yaml
model:
  enable_compression: true
  compress_threshold: 3000
```

完整改动说明与适配器兼容性细节，见源码仓库 `python_sdk/test/swe-agent接入.md`。

> **说明**
>
> 适配器针对特定 SWE-agent 版本验证（基线 1.1.0 附近），跨版本升级时以 `python_sdk/docs/` 中固定的版本基线为准，不应默认最新上游版本与当前适配器兼容。

## 接入 mini-swe-agent

mini-swe-agent 提供模型包装器与一键创建两种方式：

```python
from sccs.adapters import (
    LitellmModelWithCompression,
    wrap_model_with_compression,
    create_agent_with_compression,
    mini_swe_install,
)

# 方式一：包装已有模型
model = wrap_model_with_compression(model, config=config)

# 方式二：直接创建带压缩的 agent
agent = create_agent_with_compression(config=config)
```

## 接入 InfiAgent

InfiAgent 接入针对 `InfiAgent/InfiAgent` 项目（不是其他同名 PyPI 包），需要固定版本源码安装，基线依赖 `openai==0.27.7`，请使用独立虚拟环境。

SCCS 运行时适配器安装两个 hook：

- `PromptTemplate.construct_scratchpad`：只在构造模型 prompt 时，把超阈值 Observation 卸载为摘要和 REF_ID。
- `AsyncReactAgent._process_agent_action`：增加 `fetch_original_data` 动作，模型需要精确原文时按 REF_ID 恢复。

```python
from sccs.adapters import infiagent_install
from sccs.core.config import SccsConfig

infiagent_install(config=SccsConfig(compress_threshold=3000))
```

原始 `AgentObservation`、对外响应和 `raw_output` 不被修改，只有进入模型的 scratchpad 被缩减。环境安装、依赖固定与 DA-Bench 验收的完整步骤，见源码仓库 `python_sdk/docs/guides/infiagent-integration.zh-CN.md`。

## 接入 LangChain / LangGraph

### 能力边界

接入层位于 `sccs.adapters.langchain_adapter`，提供：

- `langchain_wrap_chat_model(model, config=...)`：包裹 chat model，在 `invoke` / `ainvoke` / `stream` / `astream` 前压缩大工具结果。
- `bind_tools(...)` 代理：在原工具列表后自动追加 `fetch_original_data`。
- `create_sccs_react_agent(...)`：面向 LangGraph `create_react_agent` 的一站式接入。
- `create_langgraph_pre_model_hook(...)`：生成 pre-model hook，默认返回 `llm_input_messages`，不破坏图状态里的原始 `messages`。
- `create_fetch_original_data_tool(...)`：单独创建恢复工具，用于手工注册。

SCCS 默认只压缩 LangChain `ToolMessage`（转换后的 `role=tool`）与部分 SWE agent 形式的用户观察消息；普通 `HumanMessage` / `AIMessage` 不会被卸载。

### ChatModel 包裹

```python
from langchain_openai import ChatOpenAI

from sccs.adapters import langchain_wrap_chat_model
from sccs.core.config import SccsConfig

model = ChatOpenAI(model="gpt-4.1")
model = langchain_wrap_chat_model(
    model,
    config=SccsConfig(
        compress_threshold=3000,
        summary_max_chars=300,
        storage=storage,
    ),
)

model = model.bind_tools([your_existing_tool])
response = model.invoke(messages)
```

### LangGraph ReAct agent 一站式接入

应用使用 `langgraph.prebuilt.create_react_agent` 时，推荐使用封装：

```python
from sccs.adapters import create_sccs_react_agent
from sccs.core.config import SccsConfig

graph = create_sccs_react_agent(
    model=model,
    tools=[search_tool, bash_tool, read_file_tool],
    config=SccsConfig(compress_threshold=3000, summary_max_chars=300, storage=storage),
    mode="hook",
)
```

该封装等价于同时完成两件事：模型调用前压缩消息（模型看到压缩后上下文），并把 `fetch_original_data` 注册到 LangGraph 工具执行侧。只包装模型但不注册工具时，模型可能发起 `fetch_original_data` 调用，但图执行阶段会报 unknown tool。

`mode` 参数说明：

- `mode="hook"`（默认）：使用 LangGraph `pre_model_hook`，不包装模型对象，直接利用 LangGraph 为长消息裁剪提供的生命周期扩展点。
- `mode="wrapper"`：先给原 ChatModel 绑定完整工具集，再组合成标准 Runnable，适合无法使用 `pre_model_hook` 的兼容场景。

> **注意**
>
> 1. 两种方式不要在同一次模型调用中叠加，否则同一批消息会重复经过 SCCS 判断，没有收益且增加排障复杂度。
> 2. 上游已将 `langgraph.prebuilt.create_react_agent` 标记为 deprecated。本 helper 面向已使用该 API 的存量应用；新应用请在自定义 StateGraph 中直接使用 pre-model hook，或使用现代 LangChain middleware 接口。

### LangGraph pre-model hook

手写图或未使用预置 ReAct agent 时，直接在模型节点前安装 hook：

```python
from sccs.adapters import create_langgraph_pre_model_hook
from sccs.core.config import SccsConfig

pre_model_hook = create_langgraph_pre_model_hook(
    config=SccsConfig(compress_threshold=3000, summary_max_chars=300, storage=storage)
)
```

默认 hook 返回 `{"llm_input_messages": compressed_messages}`，模型看到压缩后的上下文，graph state 中的 `messages` 仍保留原结构。若需要把压缩结果写回 state，可显式指定 `output_key="messages"`。

### fetch_original_data 的注册方式

模型看到 `[REF_ID: ...]` 且摘要不足时调用 `fetch_original_data(ref_ids=[...])`，接入方式有三种：

1. 通过 `create_sccs_react_agent(...)` 自动注册到 LangGraph 工具执行侧。
2. 通过 `wrapped_model.bind_tools([...])` 自动暴露给模型。
3. 手工创建并注册：

```python
from sccs.adapters.langchain_adapter import create_fetch_original_data_tool

fetch_tool = create_fetch_original_data_tool(config=config)
tools = [your_existing_tool, fetch_tool]
```

> **说明**
>
> SCCS 使用专用 `fetch_original_data` 工具而不是复用通用 read 工具，原因是：后端无关（输入只有 ref_ids）、权限更小（只能读取 SCCS 生成的 REF 对象）、语义稳定（返回固定 JSON）、且适配层能识别回读结果并保护其不被下一轮重新压缩。

## 通用注意事项

- 摘要由规则算法生成，压缩阈值按字符数而非精确 token 数判断，接入新任务时建议先小规模验证任务质量。
- OpenAI / LiteLLM 的全局 hook 是进程级修改，多实例部署时每个进程独立安装一次即可，不要在同进程反复安装不同配置。
- 存储后端与框架接入相互独立。单进程验证可用内存后端；跨进程 / 跨节点共享必须使用 Redis 或 UBS Memory 后端，否则其他进程无法恢复 REF。

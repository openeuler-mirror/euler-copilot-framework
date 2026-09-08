# Agent Framework Integration Guide

This chapter describes how to integrate SCCS into various agent frameworks. The SCCS integration layer only handles message adaptation and tool registration and is not bound to any storage backend; memory, file, Redis, and UBS Memory backends are all injected via `SccsConfig.storage`. See the [Storage Backend User Guide](./storage_guide.md).

## Integration Overview

- Table 1 Supported frameworks and integration approaches

| Framework | Integration approach | Current behavior |
| ---- | -------- | -------- |
| OpenAI Python SDK | Global hook (`openai_install`) | Compresses request messages, injects the fetch tool, handles the synchronous restoration loop |
| LiteLLM | Global hook (`litellm_install`) | Non-streaming supports the restoration loop; streaming requests rely on the external agent to perform fetch |
| SWE-agent | Model wrapper (via the `get_model()` factory) | Handles code search, command, and test observation results |
| mini-swe-agent | Model wrapper (`LitellmModelWithCompression`) | Handles code search, command, and test observation results |
| InfiAgent | ReAct prompt and action hooks (`infiagent_install`) | Only shrinks the model scratchpad; original observations are left untouched |
| LangChain | ChatModel wrapper (`langchain_wrap_chat_model`) | Converts BaseMessage and compresses before model calls |
| LangGraph | pre-model hook or one-stop helper | Uses the compressed `llm_input_messages` while preserving the original graph state |

## Integrating with the OpenAI SDK

Install via a global hook, which patches the OpenAI Chat Completions method in the current process:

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

> [!NOTE]Caution:
>
> Do not install global hooks with different configurations repeatedly in the same process. Both the OpenAI and LiteLLM integrations are process-level monkey patches; evaluate multi-instance and concurrency scenarios first.

To uninstall the hook:

```python
from sccs.adapters import openai_uninstall

openai_uninstall()
```

## Integrating with LiteLLM

```python
from sccs.adapters import litellm_install

litellm_install(config=config)
```

> [!NOTE]Note:
>
> The LiteLLM adapter compresses only when the original request already provides tool capability, because a model without tools cannot call `fetch_original_data` to restore originals.

## Integrating with SWE-agent

SWE-agent integrates SCCS's wrapped model `LiteLLMModelWithCompression` through the `get_model()` factory without modifying the SWE-agent main loop. Integration involves two small changes:

1. Add the `enable_compression` / `compress_threshold` / `summary_max_chars` configuration fields to `GenericAPIModelConfig` in `sweagent/agent/models.py`.
2. Add a branch at the end of `get_model()`: when `enable_compression=True`, return `LiteLLMModelWithCompression` (imported from `sccs.adapters.swe_adapter`).

Then enable it in SWE-agent's model configuration YAML:

```yaml
model:
  enable_compression: true
  compress_threshold: 3000
```

For the complete change descriptions and adapter compatibility details, see `python_sdk/test/swe-agent-integration.md` (Chinese, `swe-agent接入.md`) in the source repository.

> [!NOTE]Note:
>
> The adapter is verified against a specific SWE-agent version (baseline around 1.1.0). When upgrading across versions, follow the version baseline fixed in `python_sdk/docs/`; do not assume the latest upstream version is compatible with the current adapter.

## Integrating with mini-swe-agent

mini-swe-agent offers both a model wrapper and a one-stop creation helper:

```python
from sccs.adapters import (
    LitellmModelWithCompression,
    wrap_model_with_compression,
    create_agent_with_compression,
    mini_swe_install,
)

# Option 1: wrap an existing model
model = wrap_model_with_compression(model, config=config)

# Option 2: create an agent with compression directly
agent = create_agent_with_compression(config=config)
```

## Integrating with InfiAgent

InfiAgent integration targets the `InfiAgent/InfiAgent` project (not other same-named PyPI packages) and requires installing a pinned version from source. The baseline depends on `openai==0.27.7`, so use a dedicated virtual environment.

The SCCS runtime adapter installs two hooks:

- `PromptTemplate.construct_scratchpad`: offloads above-threshold observations into summaries and REF_IDs only when constructing the model prompt.
- `AsyncReactAgent._process_agent_action`: adds the `fetch_original_data` action so the model can restore originals by REF_ID when needed.

```python
from sccs.adapters import infiagent_install
from sccs.core.config import SccsConfig

infiagent_install(config=SccsConfig(compress_threshold=3000))
```

The original `AgentObservation`, external responses, and `raw_output` are left untouched; only the scratchpad entering the model is shrunk. For the complete environment setup, dependency pinning, and DA-Bench acceptance steps, see `python_sdk/docs/guides/infiagent-integration.zh-CN.md` in the source repository.

## Integrating with LangChain / LangGraph

### Capability Boundary

The integration layer resides in `sccs.adapters.langchain_adapter` and provides:

- `langchain_wrap_chat_model(model, config=...)`: wraps a chat model and compresses large tool results before `invoke` / `ainvoke` / `stream` / `astream`.
- `bind_tools(...)` proxy: automatically appends `fetch_original_data` to the original tool list.
- `create_sccs_react_agent(...)`: one-stop integration for LangGraph `create_react_agent`.
- `create_langgraph_pre_model_hook(...)`: generates a pre-model hook that by default returns `llm_input_messages` without destroying the original `messages` in the graph state.
- `create_fetch_original_data_tool(...)`: creates the restoration tool alone for manual registration.

SCCS compresses only LangChain `ToolMessage` (the converted `role=tool`) and user observation messages used by some SWE agents; ordinary `HumanMessage` / `AIMessage` are not offloaded.

### ChatModel Wrapping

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

### LangGraph ReAct Agent One-Stop Integration

If your application uses `langgraph.prebuilt.create_react_agent`, the wrapper is recommended:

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

This wrapper accomplishes two things at once: compressing messages before model calls (the model sees the compressed context) and registering `fetch_original_data` on the LangGraph tool execution side. If you wrap only the model without registering the tool, the model may issue a `fetch_original_data` call that fails with unknown tool during graph execution.

The `mode` parameter:

- `mode="hook"` (default): uses the LangGraph `pre_model_hook` without wrapping the model object, directly leveraging the lifecycle extension point LangGraph provides for long-message trimming.
- `mode="wrapper"`: binds the full tool set to the original ChatModel first and then composes a standard Runnable, suitable for compatibility scenarios where `pre_model_hook` is unavailable.

> [!NOTE]Caution:
>
> 1. Do not stack both modes in the same model call. The same batch of messages would repeatedly pass SCCS checks, which brings no benefit and complicates troubleshooting.
> 2. Upstream has marked `langgraph.prebuilt.create_react_agent` as deprecated. This helper targets existing applications using that API; new applications should use the pre-model hook directly in a custom StateGraph, or the modern LangChain middleware interface.

### LangGraph pre-model hook

For hand-written graphs or when the preset ReAct agent is not used, install the hook directly before the model node:

```python
from sccs.adapters import create_langgraph_pre_model_hook
from sccs.core.config import SccsConfig

pre_model_hook = create_langgraph_pre_model_hook(
    config=SccsConfig(compress_threshold=3000, summary_max_chars=300, storage=storage)
)
```

The default hook returns `{"llm_input_messages": compressed_messages}`; the model sees the compressed context while the `messages` in the graph state keep the original structure. To write the compression result back into the state, specify `output_key="messages"` explicitly.

### Ways to Register fetch_original_data

The model calls `fetch_original_data(ref_ids=[...])` when it sees `[REF_ID: ...]` and the summary is insufficient. There are three registration approaches:

1. Automatically registered on the LangGraph tool execution side via `create_sccs_react_agent(...)`.
2. Automatically exposed to the model via `wrapped_model.bind_tools([...])`.
3. Manually created and registered:

```python
from sccs.adapters.langchain_adapter import create_fetch_original_data_tool

fetch_tool = create_fetch_original_data_tool(config=config)
tools = [your_existing_tool, fetch_tool]
```

> [!NOTE]Note:
>
> SCCS uses a dedicated `fetch_original_data` tool instead of reusing a generic read tool because: it is backend-agnostic (input is only ref_ids), has fewer permissions (it can only read SCCS-generated REF objects), has stable semantics (fixed JSON return), and the adaptation layer can recognize restored content and protect it from being re-compressed in the next round.

## General Precautions

- Summaries are generated by a rule-based algorithm, and the compression threshold is judged by character count rather than exact token count. Validate task quality at a small scale before integrating into new tasks.
- The global hooks of OpenAI / LiteLLM are process-level modifications. For multi-instance deployments, install once per process; do not install different configurations repeatedly in the same process.
- Storage backends are independent of framework integration. Use the memory backend for single-process verification; cross-process / cross-node sharing requires the Redis or UBS Memory backend, otherwise other processes cannot restore REFs.

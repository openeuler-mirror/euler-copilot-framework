# Installation Guide

This chapter describes the environment requirements and installation steps for each SCCS component. SCCS consists of two components, the Python SDK and the OpenClaw plugin; install whichever matches your agent framework.

## Environment Requirements

### Software Requirements (Python SDK)

- Table 1 Python SDK software requirements

| Component | Version Requirement | Remarks |
| ---- | -------- | -------- |
| Operating system | openEuler 22.03 LTS or later | Other mainstream Linux distributions, Windows, and macOS are also supported |
| Python | 3.9 or later | The core has zero third-party dependencies (pure standard library) |
| Redis (optional) | redis >= 4.0 (Python client) | Required only when using the Redis backend |
| Framework SDKs (optional) | openai >= 1.0 / litellm >= 1.40 / langchain-core >= 0.2 / langgraph >= 0.2 | Install according to the framework being integrated |

> [!NOTE]Note:
>
> InfiAgent integration requires installing a pinned version from source (the baseline depends on `openai==0.27.7`), which conflicts with other dependencies. Use a dedicated virtual environment. For details, see the [Agent Framework Integration Guide](./framework_guide.md).

### Software Requirements (OpenClaw Plugin)

- Table 2 OpenClaw plugin software requirements

| Component | Version Requirement | Remarks |
| ---- | -------- | -------- |
| OpenClaw | 2026.8.1 or later | The plugin requires `pluginApi >= 2026.8.1`; older versions (for example, 2026.5.7) do not satisfy it |
| Node.js | 22.22.3 / 24.15.0 / 25.9.0 or later | Subject to the OpenClaw CLI's own version check |
| OpenClaw runtime directory | - | The plugin is loaded via `plugins.load.paths` pointing to the plugin directory; no pre-build is required |

## Installing the Python SDK

**Step 1** Install the core package (zero third-party dependencies):

```bash
pip install sccs
```

**Step 2** Install framework and backend support as needed (optional):

```bash
pip install sccs[redis]       # Redis backend
pip install sccs[openai]      # OpenAI SDK hook
pip install sccs[litellm]     # LiteLLM hook
pip install sccs[langchain]   # LangChain wrapper
pip install sccs[langgraph]   # LangGraph pre-model hook
pip install sccs[test]        # Test suite
```

**Step 3** Verify the installation:

```bash
python -c "import sccs; print(sccs.__version__)"
```

A version number in the output (for example, `0.1.0`) indicates a successful installation.

## Installing the OpenClaw Plugin

The OpenClaw plugin (package name `sccs-context`) ships as TypeScript source. OpenClaw compiles it on the fly via jiti when loading, so no pre-build is needed, nor is a separate `openclaw` install inside the plugin directory required.

**Step 1** Place the `openclaw_plugin` directory at your deployment path, for example `/opt/sccs/openclaw_plugin`.

**Step 2** Register the plugin directory under `plugins.load.paths` in the OpenClaw configuration file:

```json
{
  "plugins": {
    "load": {
      "paths": ["/opt/sccs/openclaw_plugin"]
    }
  }
}
```

**Step 3** For the complete plugin configuration (including the `sccs-context` entry and compression parameters), please refer to the [OpenClaw Plugin User Guide](./openclaw_guide.md).

> [!NOTE]Note:
>
> If the plugin's node_modules was installed on another platform (for example, Windows), delete it and re-run `npm install && npm run build` after migrating to Linux. Native dependencies cannot be copied across platforms.

## Development Environment Installation (from Source)

Install the Python SDK development environment from the source repository:

```bash
git clone <SCCS source repository URL>
cd python_sdk

python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip

# Install as a local development package (with test dependencies)
python -m pip install -e ".[test]"

# Run tests
python -m pytest
```

> [!NOTE]Note:
>
> Do not freely combine all optional dependencies in the same virtual environment. In particular, the InfiAgent baseline depends on `openai==0.27.7`, whose interface differs from the modern OpenAI SDK, and requires a dedicated environment.

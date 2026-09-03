# 安装指南

本章节介绍 SCCS 的环境要求与各组件的安装步骤。SCCS 包含 Python SDK 与 OpenClaw 插件两个组件，可按实际使用的 Agent 框架选择安装。

## 环境要求

### 软件要求（Python SDK）

- 表 1 Python SDK 软件要求

| 组件 | 版本要求 | 备注说明 |
| ---- | -------- | -------- |
| 操作系统 | openEuler 22.03 LTS 或更高版本 | 亦支持其他主流 Linux、Windows、macOS |
| Python | 3.9 或更高版本 | 核心零第三方依赖（纯标准库） |
| Redis（可选） | redis >= 4.0（Python 客户端） | 仅使用 Redis 后端时需要 |
| 各框架 SDK（可选） | openai >= 1.0 / litellm >= 1.40 / langchain-core >= 0.2 / langgraph >= 0.2 | 按所接入框架安装 |

> **说明**
>
> InfiAgent 接入需固定版本源码安装（基线依赖 `openai==0.27.7`），与其他依赖存在冲突，请使用独立虚拟环境，详见[Agent 框架接入指南](./framework_guide.md)。

### 软件要求（OpenClaw 插件）

- 表 2 OpenClaw 插件软件要求

| 组件 | 版本要求 | 备注说明 |
| ---- | -------- | -------- |
| OpenClaw | 2026.8.1 或更高版本 | 插件要求 `pluginApi >= 2026.8.1`，旧版（如 2026.5.7）不满足 |
| Node.js | 22.22.3 / 24.15.0 / 25.9.0 或更高版本 | 以 OpenClaw CLI 自身检查结果为准 |
| OpenClaw 运行目录 | — | 插件通过 `plugins.load.paths` 指向插件目录加载，无需预构建 |

## 安装 Python SDK

**步骤1** 安装核心包（零第三方依赖）：

```bash
pip install sccs
```

**步骤2** 按需安装框架与后端支持（可选）：

```bash
pip install sccs[redis]       # Redis 后端
pip install sccs[openai]      # OpenAI SDK hook
pip install sccs[litellm]     # LiteLLM hook
pip install sccs[langchain]   # LangChain wrapper
pip install sccs[langgraph]   # LangGraph pre-model hook
pip install sccs[test]        # 运行测试套件
```

**步骤3** 验证安装：

```bash
python -c "import sccs; print(sccs.__version__)"
```

回显版本号（如 `0.1.0`）即安装成功。

## 安装 OpenClaw 插件

OpenClaw 插件（包名 `sccs-context`）为 TypeScript 源码形态，OpenClaw 加载时会通过 jiti 即时编译，无需预构建，也无需在插件目录单独安装 `openclaw` 包。

**步骤1** 将 `openclaw_plugin` 目录放置到部署路径，例如 `/opt/sccs/openclaw_plugin`。

**步骤2** 在 OpenClaw 配置文件的 `plugins.load.paths` 中登记插件目录：

```json
{
  "plugins": {
    "load": {
      "paths": ["/opt/sccs/openclaw_plugin"]
    }
  }
}
```

**步骤3** 完整的插件配置（含 `sccs-context` 条目与压缩参数）请参考[OpenClaw 插件使用指南](./openclaw_guide.md)。

> **说明**
>
> 若曾在其他平台（如 Windows）安装过插件的 node_modules，迁移到 Linux 后需删除并重新 `npm install && npm run build`，原生依赖不可跨平台复制。

## 开发环境安装（源码）

从源码仓库安装 Python SDK 开发环境：

```bash
git clone <SCCS 源码仓库地址>
cd python_sdk

python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip

# 作为本地开发包安装（含测试依赖）
python -m pip install -e ".[test]"

# 运行测试
python -m pytest
```

> **说明**
>
> 不要在同一虚拟环境中随意组合所有可选依赖。特别是 InfiAgent 基线依赖 `openai==0.27.7`，与现代 OpenAI SDK 接口不同，需独立环境。

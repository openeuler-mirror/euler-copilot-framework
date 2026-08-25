# euler-copilot-framework 开发容器（devcontainer）

## 判定结论

🟢 推荐（compose 模式）。依据 `devcontainer改造评估报告`：本项目为 FastAPI 后端，
uv 管理依赖（`requires-python ==3.11.6`），已有 Dockerfile/Jenkinsfile 容器化资产，
并依赖 PG/openGauss、MinIO、MongoDB 等中间件，适合用 compose 一键拉起开发环境。

## 快速开始

1. 安装 Docker 与 VS Code Dev Containers 扩展（或 `@devcontainers/cli`）。
2. 打开本仓库目录，执行 **Reopen in Container**（或 `devcontainer up --workspace-folder .`）。
3. 首次启动会自动：构建 openEuler 镜像 → 拉起 postgres/minio/mongo → `uv sync` 安装依赖 →
   生成 `config/config.toml` → 运行可运行子集单元测试。

## 容器内容

| 组件 | 说明 |
| --- | --- |
| 基础镜像 | `hub.oepkgs.net/openeuler/openeuler:24.03-lts-sp2`（与仓库 Dockerfile-base-x86/arm 一致，可用 `BASE_IMAGE` 覆盖） |
| 语言 | Python 3.11.6（基础镜像自带，uv 管理，`.venv` 位于 `/workspace/.venv`） |
| 工具链 | git、gcc/gcc-c++、make、cmake、nodejs/npm、jq、vim、sudo 等 |
| 中间件 | postgres(16 + pgvector)、minio、mongo(7，单节点副本集 rs0，开发凭据 dev/dev) |

应用侧主机名：`postgres`、`minio:9000`、`mongo`。已配置 `host.docker.internal` → 宿主机
（Linux 经 host-gateway 映射），config 中需要访问宿主机服务（如本机 Ollama）时可直接使用该域名。
端口映射：默认不映射任何宿主端口（避免冲突）；需要时在 docker-compose.yml 打开注释
（FastAPI 8002 / MinIO 控制台 9001）。

## 范围边界

**容器内可做**：

- 依赖安装与代码开发（uv / pytest / ruff / pre-commit 均可用）
- 当前代码树可运行子集的单元测试（见“已知限制”）
- 修改 `config/config.toml` 后 `uv run apps/main.py` 启动 FastAPI 联调

**刻意不做（保持 devcontainer 轻量、无特权）**：

- 不提供 openGauss：其镜像有 AVX512/NEON 指令集约束，开发环境用 PostgreSQL + pgvector 替代
  （同属 PG 线协议，避免 x86 低功耗 CPU 兼容性问题）
- 不内置 LLM / Embedding / RAG / AuthHub 等外部服务，需自行提供端点并在
  `config/config.toml` 中配置
- 不做生产部署形态（镜像不带运行时 `USER`/`CMD` hack，仅作开发环境）
- 默认无 `--privileged`、无 GPU 直通

## 凭据注入

- 中间件凭据默认值仅用于本地开发（docker-compose.yml 中 `${VAR:-default}`），
  可通过环境变量或 `.env` 覆盖，模板见 `.env.example`。
- 应用凭据（LLM API Key 等）通过 devcontainer.json `remoteEnv` 从宿主机环境变量透传
  （`${localEnv:LLM_API_KEY:}`），不写入镜像；`post_install.sh` 首次生成
  `config/config.toml` 时会用该值替换 `__LLM_API_KEY__` 占位符（缺省为 `EMPTY`）。
- `config/config.toml` 已被 `.gitignore` 忽略，可放心直接编辑，不会入库。

## 工作区权限

- 容器内开发用户为 `vscode`（uid 1000），`devcontainer.json` 开启
  `updateRemoteUserUID`，容器用户 UID 会自动与宿主工作区属主对齐。
- 若宿主以 root 运行（如 CI/沙箱），工作区属主为 root，需以 root 用户进入容器执行
  `post_install.sh`（`docker compose exec --user root dev bash .devcontainer/post_install.sh`）；
  常规开发机上无需任何操作。
- `PYTHONPATH=/workspace` 已注入容器环境（应用以 `uv run apps/main.py` 启动必需）。

## 资源要求与网络

- 内存 >= 4GB、磁盘 >= 10GB（`uv sync` 含 lancedb/pandas/tiktoken 等重依赖，首次较慢）。
- Python 3.11.6 由基础镜像自带（与 `requires-python ==3.11.6` 精确匹配），无需下载解释器。
- 默认 PyPI 源为阿里云镜像（`UV_DEFAULT_INDEX`，可覆盖）。
- 镜像仓库：基础镜像默认内网 `hub.oepkgs.net`（与仓库构建一致），中间件默认 Docker Hub；
  内网/无 Docker Hub 环境通过 `BASE_IMAGE` / `POSTGRES_IMAGE` / `MINIO_IMAGE` / `MONGO_IMAGE`
  环境变量覆盖（模板见 `.env.example`）。
- 缓存 volume：uv / pip 缓存、命令历史、`/tmp/euler-copilot-data`（LanceDB 数据）均已持久化，
  重建容器不丢失。

## 已知限制

1. **仓库测试套件部分陈旧（既有问题，非 devcontainer 引入）**：`tests/` 中多个用例引用当前
   代码树不存在的模块（`apps.db.mysql`、`apps.manager.*`、`apps.utils.user_exporter`、
   `apps.routers.session/qa_record/authorize`、`apps.schemas.tokens`、`apps.common.config.config`）。
   实测全量结果：**14 passed / 4 skipped / 32 failed / 19 errors**，失败项均为陈旧用例
   （旧架构模块缺失、schema/pydantic v2 未同步）。`post_install.sh` 只运行当前代码树
   实际通过的子集（14 个用例）；仓库清理测试后直接扩大该列表即可。
2. **MongoDB 使用开发凭据**（dev/dev，本地单节点 rs0）：仅限本机开发网络，不要用于任何共享/公网环境。
3. **LLM/RAG 端点**为占位值，首次启动服务不会自动可用，需按实际环境修改 `config/config.toml`。

## 常用命令

```bash
uv run pytest tests/common tests/entities   # 可运行子集
uv run pytest                               # 全部用例（当前含陈旧用例，会收集失败）
uv run apps/main.py                         # 启动 FastAPI（:8002）
pre-commit run                              # 质量门禁（仅暂存区）
```

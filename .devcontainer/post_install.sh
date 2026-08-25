#!/usr/bin/env bash
# euler-copilot-framework 依赖安装与冒烟脚本（openeuler-devcontainer skill 生成）
# 幂等：可安全重复执行
set -euo pipefail
cd /workspace

# 包源兜底：devcontainer.json 注入的 UV_DEFAULT_INDEX 优先，缺省走阿里云镜像
export UV_DEFAULT_INDEX="${UV_DEFAULT_INDEX:-https://mirrors.aliyun.com/pypi/simple/}"
# uv tool 安装的可执行文件目录（root/vscode 用户均生效）
export PATH="${HOME}/.local/bin:${PATH}"

# 工作区由宿主机挂载，标记为安全目录（避免 git/pre-commit 的 dubious ownership 报错）
git config --global --add safe.directory /workspace 2>/dev/null || true

echo "==> [1/5] Python 依赖（uv sync）"
command -v uv >/dev/null 2>&1 || sudo python3 -m pip install uv
# 仓库无 uv.lock（.gitignore 忽略），首次同步会解析依赖并生成锁文件
uv sync

echo "==> [2/5] 生成本地开发配置 config/config.toml"
if [ ! -f config/config.toml ]; then
  if [ -f .devcontainer/config.toml.example ]; then
    mkdir -p config
    python3 - "${LLM_API_KEY:-}" <<'PY'
import pathlib
import sys

src = pathlib.Path(".devcontainer/config.toml.example").read_text(encoding="utf-8")
out = src.replace("__LLM_API_KEY__", sys.argv[1] or "EMPTY")
pathlib.Path("config/config.toml").write_text(out, encoding="utf-8")
PY
    echo "  已生成 config/config.toml（开发占位配置；凭据请直接编辑该文件）"
  fi
else
  echo "  config/config.toml 已存在，跳过生成"
fi

echo "==> [3/5] pre-commit hooks（可选）"
if [ -f .pre-commit-config.yaml ]; then
  if ! command -v pre-commit >/dev/null 2>&1; then
    uv tool install pre-commit >/dev/null 2>&1 || true
  fi
  pre-commit install >/dev/null 2>&1 || true
fi

echo "==> [4/5] 单元测试（当前代码树可运行子集）"
# 说明：仓库 tests/ 目录大量用例为陈旧测试（引用已不存在的 apps.db/apps.manager/
# apps.utils 等旧架构模块，或未随 pydantic v2 / schema 变更同步），属仓库既有问题，
# 详见 README.devcontainer.md“已知限制”。此处只运行当前代码树实际通过的子集，
# 仓库清理测试后可直接扩大该列表。
uv run pytest \
  tests/common/test_cryptohub.py \
  tests/common/test_security.py \
  tests/common/test_config.py::test_init_with_default_config \
  tests/common/test_config.py::test_init_with_prod_env \
  tests/common/test_config.py::test_get_config \
  tests/common/test_wordscheck.py::TestWordsCheck::test_check_disabled \
  tests/common/test_wordscheck.py::TestWordsCheck::test_check_with_sensitive_word \
  tests/common/test_wordscheck.py::TestWordsCheck::test_singleton \
  tests/entities/test_plugin.py::TestStep::test_invalid_step \
  tests/entities/test_request_data.py::TestRequestData::test_question_max_length \
  tests/entities/test_response_data.py::TestResponseData::test_valid_response_data \
  tests/entities/test_response_data.py::TestQaRecordData::test_invalid_qa_record_data \
  -q

echo "==> [5/5] 完成"
echo "    启动服务: uv run apps/main.py    （FastAPI 监听 :8002）"
echo "    运行全部测试: uv run pytest"

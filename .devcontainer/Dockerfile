# euler-copilot-framework devcontainer
#
# 资源要求（首次构建 / uv sync）：内存 >= 4GB，磁盘 >= 10GB
#
# 基础镜像与仓库自身 Dockerfile-base-x86/arm 对齐（openEuler 24.03-lts-sp2），
# 保证 dnf 包名、glibc 与系统库和发布形态一致。
# 内网默认 hub.oepkgs.net（与仓库构建一致）；公网环境可覆盖
# BASE_IMAGE=openeuler/openeuler:24.03-lts-sp2
# 内网镜像源不写死：PyPI 默认走阿里云镜像，可通过 devcontainer.json 的
# UV_DEFAULT_INDEX（remoteEnv）覆盖；dnf 源由 BASE_IMAGE 决定。
ARG BASE_IMAGE=hub.oepkgs.net/openeuler/openeuler:24.03-lts-sp2
FROM ${BASE_IMAGE}

ARG USERNAME=vscode
ARG USER_UID=1000
ARG USER_GID=1000
ARG TZ=Asia/Shanghai
# dnf 镜像源（默认华为云，与仓库 Dockerfile-base-x86/arm 一致；可覆盖为内网镜像）
ARG DNF_MIRROR=repo.huaweicloud.com/openeuler

ENV TZ="${TZ}" \
    SHELL=/bin/bash \
    EDITOR=vim \
    PYTHONDONTWRITEBYTECODE=1

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# openEuler dnf 系统依赖：对齐仓库 Dockerfile-base-x86/arm，并补齐开发工具链。
# file(file-libs) 提供 libmagic，python-magic 运行依赖。
RUN sed -i "s|repo.openeuler.org|${DNF_MIRROR}|g" /etc/yum.repos.d/openEuler.repo \
    && sed -i '/metalink/d' /etc/yum.repos.d/openEuler.repo \
    && sed -i '/metadata_expire/d' /etc/yum.repos.d/openEuler.repo \
    && dnf install -y \
    ca-certificates \
    cmake \
    curl \
    file \
    findutils \
    gcc \
    gcc-c++ \
    git \
    jq \
    make \
    nodejs \
    npm \
    openssh-clients \
    procps-ng \
    python3 \
    python3-devel \
    python3-pip \
    shadow-utils \
    sudo \
    tar \
    unzip \
    vim \
    wget \
    which \
  && dnf clean all \
  && rm -rf /var/cache/dnf

# 非 root 开发用户（devcontainer remoteUser）
# 命令历史持久化：写入挂载卷 /commandhistory（按用户分文件，避免 root/vscode 互相覆盖）
RUN groupadd --gid "${USER_GID}" "${USERNAME}" \
  && useradd --uid "${USER_UID}" --gid "${USER_GID}" -m "${USERNAME}" -s /bin/bash \
  && echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/${USERNAME}" \
  && chmod 0440 "/etc/sudoers.d/${USERNAME}" \
  && mkdir -p /workspace /commandhistory /home/${USERNAME}/.cache/uv /home/${USERNAME}/.cache/pip \
  && chown -R "${USERNAME}:${USERNAME}" /workspace /commandhistory /home/${USERNAME}/.cache \
  && printf '\n# 命令历史持久化（/commandhistory 挂载卷）\nexport HISTFILE="/commandhistory/.bash_history_${USER}"\nexport HISTFILESIZE=10000\nexport HISTSIZE=10000\nPROMPT_COMMAND="history -a; ${PROMPT_COMMAND:-}"\n' >> "/home/${USERNAME}/.bashrc" \
  && printf '\n# 命令历史持久化（/commandhistory 挂载卷）\nexport HISTFILE="/commandhistory/.bash_history_${USER}"\nexport HISTFILESIZE=10000\nexport HISTSIZE=10000\nPROMPT_COMMAND="history -a; ${PROMPT_COMMAND:-}"\n' >> /root/.bashrc

ENV PATH="/home/${USERNAME}/.local/bin:/usr/local/bin:${PATH}"

# uv（从 PyPI 阿里云镜像安装，避免 GitHub release 下载在国内网络下的不稳定性；
# 仓库 Dockerfile-base-x86/arm 亦使用镜像源安装依赖）
# Python 3.11.6 由 openEuler 24.03-lts-sp2 基础镜像自带（python3-3.11.6-*），
# 正好满足 pyproject.toml 的 requires-python ==3.11.6，无需再下载解释器；
# 与仓库 Dockerfile-base-x86/arm 的 uv sync 行为一致。
RUN python3 -m pip install --no-cache-dir --index-url https://mirrors.aliyun.com/pypi/simple/ uv

WORKDIR /workspace
USER ${USERNAME}

# OpenCode Bridge 桥接器安装教程

## 一、产品概述

OpenCode Bridge 是一款**通用型智能桥接服务**，可快速打通各类主流通讯平台，实现消息互通、指令转发与统一管理。

> [!NOTE]说明
> `opencode-bridge` 为第三方社区项目（上游仓库当前处于暂停维护状态）。其飞书接入能力仅面向中国大陆版飞书（`open.feishu.cn`），暂不支持国际版 Lark（`open.larksuite.com`）。

### 支持平台

支持飞书、个人微信、企业微信、QQ、钉钉、Discord、WhatsApp、Telegram。

### 核心能力

#### 特色增强能力

- Cron 定时计划任务
- 主动心跳保活
- 可视化后台配置

#### 原生基础能力

- 权限闭环管理
- 问答卡片推送
- 对话上下文隔离
- 文件发送
- 会话绑定续连
- 权限透传、指令透传

---

## 二、一键安装部署教程

> [!NOTE]说明
>
> - 环境要求：已安装 `Git`、`Node.js`（推荐 20.18.2 及以上，openEuler 24.03 LTS SP3/SP4 默认源提供 20.18.2；若安装最新版 `opencode-bridge` v3.1+，建议使用 20.19+ 或 22 LTS）。
> - 全流程采用自动化脚本，无需手动配置复杂参数。

### 1. 拉取代码并安装依赖

```sh
# 克隆项目源码
git clone https://github.com/HNGM-HP/opencode-bridge.git
cd opencode-bridge

# 【推荐】使用国内镜像加速安装依赖
npm install --include=dev --registry=https://registry.npmmirror.com

# 赋予脚本执行权限
chmod +x ./scripts/*.sh
```

#### 可选优化（加快安装速度）

跳过不必要的二进制文件下载：

```sh
export ELECTRON_SKIP_BINARY_DOWNLOAD=1
export PUPPETEER_SKIP_DOWNLOAD=1
```

### 2. 执行自动化部署

```sh
./scripts/deploy.sh
```

脚本会自动完成环境检查、配置初始化、端口分配等操作。

### 3. 启动桥接器服务

```sh
./scripts/start.sh
```

启动成功后，服务将在后台持续运行。

### 4. 访问可视化配置后台

- **本地访问**：`http://localhost:4098`
- **远程访问**：`http://[你的服务器IP]:4098`

### 5. 部署成功验证

打开地址后，出现**桥接器可视化配置页面**，即代表安装启动完成。

![桥接器配置页面](./pictures/桥接器配置页面.png)

### 6. 基础配置（必做）

在桥接器可视化后台中，点击左侧导航栏 **OpenCode 对接**，按以下两种方式**二选一**完成服务连接与启动模式配置：

#### 方式一：由 Bridge 统一启动 OpenCode（推荐，单机共享）

适用于单用户本机场景，可避免 Witty CLI 与 Bridge 重复拉起 `opencode serve` 或产生 Basic Auth 认证冲突：

1. 若此前已运行过 `witty`，先执行以下命令停止其托管的 OpenCode 实例：

   ```sh
   witty server stop
   ```

2. 在左侧导航栏 **OpenCode 对接** > **服务连接** 卡片中填写以下参数：

   - **OpenCode 服务地址（`OPENCODE_HOST`）**：填写 `127.0.0.1`（或 `localhost`，默认 `localhost`；推荐 `127.0.0.1` 以避免 IPv6 解析差异）。
   - **OpenCode 端口（`OPENCODE_PORT`）**：填写 `4096`（默认 `4096`）。
   - **OpenCode 配置文件路径（`OPENCODE_CONFIG_FILE`）**：openEuler Witty CLI 受管路径为 `/etc/opencode/opencode.json`。

   ![配置openCode的ip和端口](./pictures/配置openCode的ip和端口.png)

3. 在 **自动启动 OpenCode** 卡片中开启 **自动启动 OpenCode** 开关，然后点击右侧 **保存配置**。

   > [!NOTE]说明
   > `opencode-bridge` v3.0.3 及以上版本已移除自定义启动命令输入框，开启开关后默认在后台执行 `opencode serve`；若使用旧版 v2.9.x（如下图所示），保持 **OpenCode 启动命令（`OPENCODE_AUTO_START_CMD`）** 为默认值 `opencode serve` 即可。

   ![配置openCode的启动命令](./pictures/配置openCode的启动命令.png)

4. `witty` 检测到本地无密码 `127.0.0.1:4096` 实例时会自动复用。建议同时在 Witty 配置中将 `server.idle_timeout_minutes` 设为 `0`（避免 30 分钟空闲回收；无密码模式仅限单用户本机回环使用）。采用本方式**无需执行第 7 节**。

#### 方式二：复用 Witty 已启动的带认证实例

Witty CLI 自动拉起的 `opencode serve` 会强制启用随机 `OPENCODE_SERVER_PASSWORD`（存放在 `~/.local/state/witty/server-state.json`）且默认 30 分钟空闲自动回收。若需直接复用该实例，请按以下步骤配置：

1. 在左侧导航栏 **OpenCode 对接** > **服务连接** 卡片中按方式一填写 `OPENCODE_HOST=127.0.0.1`、`OPENCODE_PORT=4096` 与 `OPENCODE_CONFIG_FILE=/etc/opencode/opencode.json`。
2. 在 **Basic Auth 认证** 卡片中填写服务端认证凭据：

   - **用户名（`OPENCODE_SERVER_USERNAME`）**：填写 `opencode`（默认值）。
   - **密码（`OPENCODE_SERVER_PASSWORD`）**：填写 `~/.local/state/witty/server-state.json` 中记录的密码（注意：Witty 重建服务时该密码会轮换，需同步更新）。

3. 在 **自动启动 OpenCode** 卡片中关闭 **自动启动 OpenCode** 开关，并点击右侧 **保存配置**。
4. 在 Witty 配置中将 `server.idle_timeout_minutes` 设为 `0`，并继续执行第 7 节使用 `--no-opencode` 参数重启 Bridge。

配置保存后，桥接器即可正常对接服务运行。

### 7. 特殊配置（仅方式二需要）

> [!NOTE]说明
> 本节**仅适用于复用已有 `opencode serve`（即第 6 节方式二）的场景**；采用第 6 节方式一时请直接跳过。

进入项目目录（若当前已在 `opencode-bridge` 目录中，可跳过切换目录）并使用 `--no-opencode` 参数重启服务，使 Web 后台中关闭 **自动启动 OpenCode** 的配置生效：

```sh
# 若当前已在 opencode-bridge 目录中，可跳过切换目录
cd /path/to/opencode-bridge
./scripts/start.sh --no-opencode
```

> [!NOTE]说明
> `./scripts/start.sh` 启动时不会读取 `.env` 中的 `OPENCODE_AUTO_START=false`，因此需在 Web 后台关闭 **自动启动 OpenCode** 并以 `./scripts/start.sh --no-opencode` 重启生效。`.env` 中的 `OPENCODE_AUTO_START=false` 仅作首次初始化或无 Web 界面场景的兜底配置。

如需通过 `.env` 兜底配置，可在项目根目录编辑 `.env` 后再执行上述重启命令：

```sh
# 若当前已在 opencode-bridge 目录中，可跳过切换目录
cd /path/to/opencode-bridge
vim .env
```

在 `.env` 文件中添加如下配置并保存：

```sh
OPENCODE_AUTO_START=false
```

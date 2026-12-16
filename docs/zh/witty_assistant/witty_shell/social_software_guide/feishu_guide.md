# 飞书连接 OpenCode 部署教程

## 一、概述

本部署教程旨在通过 OpenCode Bridge（`opencode-bridge`）将 OpenCode 与飞书进行连接，以实现飞书内的智能助手功能。核心依赖为飞书开放平台企业自建应用（`App ID` / `App Secret`）、`opencode-bridge` 桥接器及本地 Witty / OpenCode 环境；飞书 CLI（`@larksuite/cli`）为可选扩展工具，仅在希望让 AI 智能体调用飞书云文档、日历、多维表格等 CLI 技能，或通过命令快捷创建应用时按需安装。

> [!NOTE]说明
> 当前 `opencode-bridge` 仅对接中国大陆版飞书开放平台（[open.feishu.cn](https://open.feishu.cn/app)），暂不支持国际版 Lark（`open.larksuite.com`）。

## 二、安装步骤

### 1. 前提条件

- 已有飞书企业账号，并具备企业管理员权限（或可联系企业管理员在[飞书管理后台](https://feishu.cn/admin)的 **工作台** > **应用管理** 审批并发布企业自建应用；权限配置参考[《飞书开放平台：申请 API 权限》](https://open.feishu.cn/document/ukTMukTMukTM/uQjN3QjL0YzN04CN2cDN)）。
- 已安装 Node.js 环境（建议版本 `20.18.2` 及以上，openEuler 24.03 LTS SP3/SP4 默认源提供 `20.18.2`，与后续 `npm` 安装依赖兼容；若需安装可选的最新版 `npx skills` 技能管理工具，请使用 Node.js `22.20` 及以上版本，或在 Node.js 20 环境下固定 `npx skills@1.5.18`）。
- 已安装 `opencode-bridge`（参考[《OpenCode Bridge 桥接器安装教程》](./bridge_introduce.md)）。
- 已安装 witty 与 opencode，并完成基础部署（参考[《Witty CLI 安装教程》](../deploy_guide/deployment.md)）。

### 2. 创建并配置飞书企业自建应用（必需）

`opencode-bridge` 通过飞书官方 Node SDK 直接对接企业自建应用，无需依赖飞书 CLI 即可完成连接。完整开发流程可参考[《飞书开放平台：企业自建应用开发流程》](https://open.feishu.cn/document/home/introduction-to-custom-app-development/self-built-application-development-process)。

#### 步骤 2.1 创建企业自建应用并开启机器人能力

1. 登录[飞书开发者后台](https://open.feishu.cn/app)，在 **企业自建应用** 页签点击 **创建企业自建应用**，填写应用名称、描述和图标并完成创建。
2. 进入应用详情页，在左侧导航栏选择 **应用能力** > **添加应用能力**，启用 **机器人** 能力（参考[《如何启用机器人能力》](https://open.feishu.cn/document/uAjLw4CM/ugTN1YjL4UTN24CO1UjN/trouble-shooting/how-to-enable-bot-ability)）。
3. 在左侧导航栏进入 **基础信息** > **凭证与基础信息**，复制并妥善保存 **App ID** 和 **App Secret**，后续配置 `opencode-bridge` 时需用到。

#### 步骤 2.2 配置应用身份权限（Tenant Scopes）

在应用详情页左侧导航栏进入 **开发配置** > **权限管理**，开通以下**应用身份**（`tenant_access_token`）权限（参考[《申请 API 权限》](https://open.feishu.cn/document/ukTMukTMukTM/uQjN3QjL0YzN04CN2cDN)）：

| 能力分组 | 权限标识（Tenant Scope） | 用途与说明 |
| --- | --- | --- |
| 消息读写与撤回 | `im:message` | 发送/回复文本与卡片、流式更新卡片、撤回消息 |
| 接收消息事件 | `im:message.p2p_msg:readonly`、`im:message.group_at_msg:readonly`、`im:message.group_msg` | 接收单聊消息、群聊 `@机器人` 消息及（按需）群内全量消息 |
| 表情回应 | `im:message.reactions:read`、`im:message.reactions:write_only` | 读取与添加消息表情回应 |
| 群与成员管理 | `im:chat`、`im:chat.members:read`、`im:chat.members:write_only` | 心跳检测、建群、查群成员、拉人进群及清理无效群 |
| 消息资源收发 | `im:resource` | 上传/下载图片与文件附件并转发给 OpenCode |

其中 `im:message.group_msg` 属敏感权限，仅在关闭 **必须 @ 机器人才响应** 监听群内全量消息时按需开通。可点击权限管理页的 **批量导入/导出权限**，直接粘贴以下 JSON 批量导入（若无需监听群内非 `@` 全量消息，可按最小权限原则删除 `im:message.group_msg`）：

```json
{
  "scopes": {
    "tenant": [
      "im:message",
      "im:message.p2p_msg:readonly",
      "im:message.group_at_msg:readonly",
      "im:message.group_msg",
      "im:message.reactions:read",
      "im:message.reactions:write_only",
      "im:chat",
      "im:chat.members:read",
      "im:chat.members:write_only",
      "im:resource"
    ],
    "user": []
  }
}
```

#### 步骤 2.3 配置长连接事件、卡片回调与发布版本

> [!WARNING]注意
> 在飞书开发者后台保存 **使用长连接接收事件** 前，需先完成**第 4 节**，在 `opencode-bridge` 中填入 `App ID` 与 `App Secret` 并启动服务，确保本地 WebSocket 长连接客户端在线后再返回后台保存。

1. 在应用详情页左侧导航栏进入 **开发配置** > **事件与回调**：在 **事件配置** 中将订阅方式选择为 **使用长连接接收事件**（WebSocket 模式，无需公网 IP 且内置通信加密，`opencode-bridge` 中的 `Encrypt Key` 与 `Verification Token` 可留空；参考[《使用长连接接收事件》](https://open.feishu.cn/document/ukTMukTMukTM/uYDNxYjL2QTM24iN0EjN/event-subscription-configure-/request-url-configuration-case)），并按下表添加必需事件，同时在 **回调配置**（长连接方式）添加 `card.action.trigger` 回调。
2. **发布应用版本（必做）**：进入左侧导航栏 **应用发布** > **版本管理与发布**，点击 **创建版本** 填写版本号并点击 **申请线上发布**。
3. **管理员审批**：由企业管理员登录[飞书管理后台](https://feishu.cn/admin)，进入 **工作台** > **应用管理** 审批通过后，所配置的机器人能力、权限与事件订阅才会正式生效（可在右上角 **设置管理规则** 中配置自建应用免审规则，参考[《发布与审核自建应用》](https://open.feishu.cn/document/home/intro-to-custom-app-review)）。

必需事件与回调清单：

| 类型 | 标识 | 是否必需 | 用途 |
| --- | --- | --- | --- |
| 事件 | `im.message.receive_v1` | 必需 | 接收单聊/群聊消息（参考[《接收消息事件》](https://open.feishu.cn/document/server-docs/im-v1/message/events/receive)） |
| 事件 | `im.message.recalled_v1` | 必需 | 监听消息撤回并触发 `/undo` 会话回滚 |
| 事件 | `im.chat.member.user.deleted_v1` | 必需 | 成员退群后清理生命周期状态 |
| 事件 | `im.chat.disbanded_v1` | 必需 | 群解散后清理本地会话映射 |
| 回调 | `card.action.trigger` | 必需 | 在 **回调配置**（长连接方式）添加，用于处理权限确认、问答与控制面板卡片交互（参考[《卡片回传交互回调》](https://open.feishu.cn/document/uAjLw4CM/ukzMukzMukzM/feishu-cards/card-callback-communication)） |
| 事件 | `im.message.message_read_v1` | 可选 | 已读回执兼容 |

> [!NOTE]说明
> 企业自建应用在企业内部使用基础机器人与单聊/群聊 `@` 权限时，**无需组织认证即可生效**，关键在于完成**版本发布并通过企业管理员审批**（其中 `im:message.group_msg` 等敏感权限默认需要管理员审核；仅在涉及部分高级企业能力或跨企业对外协作时，才需要完成企业组织认证）。

### 3. 安装飞书 CLI（选装，推荐安装）

飞书 CLI（`@larksuite/cli`）是面向飞书开放平台的命令行工具，涵盖消息、云文档、多维表格、日历等业务域，提供 200+ 命令及 AI 智能体技能。**仅用于桥接飞书与 OpenCode 对话时可跳过本节**；若希望让 OpenCode 智能体直接操作飞书云文档/日历/多维表格，或希望通过命令行一键创建飞书应用，可按需安装。

#### 步骤 3.1 下载并安装飞书 CLI

执行以下命令安装：

```sh
# 通过国内 npm 源安装飞书 CLI
npm install -g @larksuite/cli --registry=https://registry.npmmirror.com

# 安装 CLI SKILL（选装：仅需让 Agent 调用飞书文档/日历等 CLI 技能时安装，仅桥接飞书对话可跳过；依赖 GitCode 镜像仓库加速访问）
npx skills add https://gitcode.com/gh_mirrors/cli414/cli.git -y -g
```

> [!NOTE]说明
> 上游 `skills` 工具最新版（`>= 1.5.19`）要求 Node.js `>= 22.20`。若当前环境为 openEuler 默认的 Node.js `20.18.2`，请使用固定版本执行 `npx skills@1.5.18 add https://gitcode.com/gh_mirrors/cli414/cli.git -y -g`。

#### 步骤 3.2 初始化并授权飞书 CLI

```sh
# 初始化飞书 CLI 配置（可选择一键创建新应用，或绑定步骤 2.1 已创建应用的 App ID / App Secret）
lark-cli config init

# 登录飞书账号进行用户级 OAuth 授权（可选，仅用于让 CLI 以个人身份调用云文档/日历等用户态接口）
lark-cli auth login --recommend
```

若在 `lark-cli config init` 中选择一键创建应用，系统会在飞书开放平台的 **企业自建应用** 中生成一个新应用并返回 `App ID` 和 `App Secret`。**注意**：`lark-cli auth login --recommend` 仅完成用户级 OAuth 授权（`user_access_token`），**不会**替代步骤 2.1–2.3 中在开发者后台开启机器人能力、开通应用身份（Tenant）权限、配置 WebSocket 长连接事件与发布应用版本的操作。

图示指引：

![飞书CLI机器人](./pictures/飞书CLI机器人.png)

![获取App ID和App Secret](./pictures/获取飞书CLI机器人的App_ID和App_Secrect.png)

### 4. 通过 opencode-bridge 配置飞书

1. 进入 OpenCode Bridge 配置中心（默认 `http://localhost:4098`），在左侧导航栏点击 **平台接入**，找到 **飞书（Lark）配置** 并开启 **启用飞书** 开关。
2. 在配置页面中，填写创建飞书企业自建应用时获取的 `App ID` 和 `App Secret`（采用长连接模式时，`Encrypt Key` 和 `Verification Token` 可留空）。
3. 点击 **保存配置**，完成飞书与 `opencode-bridge` 的关联。

图示指引：

![填写飞书CLI获取的App ID和App Secret](./pictures/填写飞书CLI机器人的App_ID和App_Serect.png)

配置完成后，启动或重启 `opencode-bridge` 服务，使配置生效并建立 WebSocket 长连接：

```sh
# 若当前已在 opencode-bridge 目录中，可跳过切换目录
cd /path/to/opencode-bridge
./scripts/start.sh
```

> [!NOTE]说明
> 若在[《OpenCode Bridge 桥接器安装教程》](./bridge_introduce.md)中采用了复用已有 `opencode serve` 的方式，请改用 `./scripts/start.sh --no-opencode` 启动。服务启动且长连接在线后，请确认已完成**步骤 2.3** 中的长连接事件保存与应用版本发布。

### 5. 验证连接

1. 在飞书中创建一个新的群聊（或直接搜索并打开与机器人的单聊窗口）。
2. 若使用群聊，邀请创建飞书企业自建应用时配置的机器人加入该群聊。
3. 在群聊中 `@机器人`（或在单聊中直接）发送消息，观察是否能够触发 OpenCode 智能助手响应；若无响应或报错，请参考[三、常见问题说明](#三常见问题说明)。

图示指引：

![使用飞书CLI机器人](./pictures/使用飞书CLI机器人.png)

## 三、常见问题说明

- 若 `npm` 安装失败：检查 Node.js 版本是否达到 `20.18.2` 及以上，可尝试清除 npm 缓存（`npm cache clean -f`）后重新安装，并确保 [npm mirror](https://registry.npmmirror.com) 源可正常访问。
- 若 CLI SKILL 安装失败：
  - 若报 Node.js 版本不兼容（`EBADENGINE` 或语法错误）：新版 `skills` CLI 要求 Node.js `>= 22.20`，在 Node.js 20 环境下请改用 `npx skills@1.5.18 add https://gitcode.com/gh_mirrors/cli414/cli.git -y -g`。
  - 若网络超时：检查网络是否能访问 GitCode 镜像仓库，若无法访问，可直接从[飞书 CLI 官方仓库](https://github.com/larksuite/cli)获取相关资源。
- 若连接验证失败、机器人无响应或提示权限不足，请按以下顺序排查：
  1. 确认 `App ID` 和 `App Secret` 填写正确、Web 配置中心已开启 **启用飞书** 开关且 `opencode-bridge` 已重启。
  2. 确认已在[飞书开发者后台](https://open.feishu.cn/app)开启 **机器人** 能力、开通步骤 2.2 所列应用身份权限，并在 **事件与回调** 中订阅了必需事件及 `card.action.trigger` 回调。
  3. 确认配置 **使用长连接接收事件** 前 `opencode-bridge` 已处于运行状态（否则后台会因检测不到长连接客户端而无法保存）。
  4. 确认所有权限、能力或事件修改后，均已在 **版本管理与发布** 创建并发布了新版本，且企业管理员已在[飞书管理后台](https://feishu.cn/admin)审批通过。
  5. 确认当前测试账号在应用的 **可用范围** 内，且机器人已加入目标群聊。
  6. 在 OpenCode Bridge 配置中心 **日志管理** 中查看 WebSocket 长连接与 OpenCode 服务连接日志。

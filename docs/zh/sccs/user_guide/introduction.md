# 前言

## 概述

本文档介绍了 SCCS（Simple Compression Context Storage）的使用方法，对 SCCS 上下文压缩系统的安装配置、Agent 框架接入、OpenClaw 插件使用和存储后端管理等各项功能做了详细介绍，同时提供了常见的问题解答，详细请参考对应手册。

## 读者对象

本文档主要适用于 SCCS 的使用人员。使用人员必须具备以下经验和技能：

- 熟悉 openEuler 操作系统相关情况。
- 熟悉 Python 或 Node.js 开发环境的使用。
- 有 LLM Agent（大模型智能体）应用的开发或使用经验。

## 修改记录

| 文档版本 | 发布日期 | 修改说明 |
| -------- | ------------ | ---------------- |
| 01 | 2026-09-03 | 第一次正式发布。 |

## 介绍

### 免责声明

- SCCS 压缩与卸载的内容来源于 Agent 工具输出，可能包含源代码、密钥、日志和个人数据，请妥善管理存储后端的访问权限与数据保留策略。
- REF_ID 基于内容 MD5 摘要生成，仅用于内容寻址，不是不可猜测的安全令牌。请勿将 SCCS 直接暴露为面向公网的多租户公共服务。
- 摘要由确定性规则算法生成，不消耗额外 token，但不保证保留完成任务所需的全部语义，任务效果请以实际验收为准。
- 在您使用 SCCS 前，应当确认您为应用程序的所有者或已获得所有者的充足授权同意。
- 除非法律法规或双方合同另有规定，openEuler 社区对压缩与分析结果不做任何明示或暗示的声明和保证，不对分析结果的适销性、满意度、非侵权性或特定用途适用性等作出任何保证或者承诺。
- 您根据压缩结果所采取的任何行为均应符合法律法规的要求，并由您自行承担风险。
- 未经所有者授权，任何个人或组织均不得使用 SCCS 及相关数据从事任何活动。openEuler 社区不对由此造成的一切后果负责，亦不承担任何法律责任。必要时，将追究其法律责任。

### SCCS 简介

SCCS 是面向 LLM Agent 的上下文压缩与中间数据卸载系统（Context Compression & Intermediate-Data Offloading）。

Agent 在执行代码搜索、文件读取、数据库查询、测试和数据分析时，经常产生很大的工具输出。这些输出一旦进入消息历史，就会在后续每次模型调用中重复发送，带来输入 token 与调用成本持续增长、长上下文增加模型延迟并干扰任务判断、多进程或多节点难以共享大结果等问题。

SCCS 把 Agent 执行时产生的大工具输出从模型上下文中卸载到存储后端，在发送给模型的消息里只保留摘要 + `[REF_ID: ...]`；当摘要不足以完成任务时，模型通过 `fetch_original_data` 工具按需恢复原文。接入框架与存储后端相互独立，可任意替换。

SCCS 不是通用长期记忆系统，也不负责保存用户画像、知识库或跨会话语义记忆，当前聚焦于一次 Agent 任务内的大工具结果管理。

### 核心机制

```text
大工具输出（超过阈值）
      │  压缩
      ▼
[REF_ID: <md5>] (Summary: ...)   ← 发给模型的内容；原文存入存储后端（TTL）
      │
      │  模型判断摘要不足 → 调用 fetch_original_data(ref_ids=[...])
      ▼
{ items: [{ref_id, content}], missing_ref_ids }   ← 恢复原文，且永不二次压缩（循环保护）
```

- **压缩**：超过阈值的工具输出被替换为 `[REF_ID: <md5>]` + 非 LLM 结构化摘要，原文以 `ctx:<md5>` 为键存入存储后端。
- **恢复**：`fetch_original_data` 按 REF_ID 取回原文，返回 `{items, missing_ref_ids}`。
- **循环保护**：`fetch_original_data` 的结果和已含 REF_ID 的内容不会被再次压缩。
- **上下文感知**：识别任务阶段（探索 / 分析 / 编辑）与重要消息，动态调整压缩阈值，保护最近的指令与错误相关上下文。
- **可观测**：每轮记录压缩前后字符数、压缩率与累计节省。

### 场景内容

- **代码 Agent**：代码搜索、文件读取、测试日志等大输出反复进入后续 prompt 的场景（如 SWE-bench 类修库任务），是 SCCS 收益最典型的场景。
- **数据分析 Agent**：沙箱执行产生大段 stdout 输出的场景（如 InfiAgent / DA-Bench），只有实际打印并进入后续 prompt 的观察内容才会被卸载。
- **工作流 Agent**：基于 LangChain / LangGraph / OpenClaw 等框架构建的智能体应用，通过 hook 或插件形式零侵入接入。

### 组件构成

SCCS 发行包包含两个组件，如表 1 所示。

- 表 1 SCCS 组件说明

| 组件 | 形态 | 说明 |
| ---- | ---- | ---- |
| python_sdk | Python SDK（pip 包 `sccs`） | 核心零第三方依赖（纯标准库），提供 OpenAI / LiteLLM / SWE-agent / mini-swe-agent / InfiAgent / LangChain / LangGraph 等适配层 |
| openclaw_plugin | OpenClaw 插件（`sccs-context`） | TypeScript 版实现，面向 OpenClaw agent 框架，无需预构建即可加载 |

两个组件共用同一套 REF_ID 协议，核心机制一致，可按所用框架任选其一。

### 访问和使用

SCCS 通过 Python 包或 OpenClaw 插件形式接入 Agent 应用使用。安装方法请参考[安装指南](./installation.md)。首次使用请参考[快速入门](./quick_start.md)。各框架的接入方法请参考[Agent 框架接入指南](./framework_guide.md)与[OpenClaw 插件使用指南](./openclaw_guide.md)。

### 许可证

SCCS 两个组件均以 Mulan PSL v2（木兰宽松许可证，第2版）授权发布，详见各组件目录下的 LICENSE 文件。

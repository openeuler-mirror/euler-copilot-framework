# xlite | openEuler 容器镜像

## 维护信息

- openEuler 官方 xlite 昇腾容器镜像

- 维护方:[openEuler SIG-Intelligence](https://www.openeuler.org/zh/sig/sig-intelligence)

- 获取帮助:[openEuler SIG-Intelligence](https://www.openeuler.org/zh/sig/sig-intelligence)(邮件列表 <intelligence@openeuler.org>)、[openEuler 社区](https://atomgit.com/openeuler/community)

## 基础介绍

![xlite logo](images/logo.png)

当前 xlite 容器镜像基于 [openEuler](https://repo.openeuler.org/) 发行版构建。本仓库免费使用,且不受单用户速率限制。

[xlite](https://atomgit.com/openeuler/GVirt) 是 GVirt 的轻量级推理运行时前端,提供 C++ 模型图以及面向昇腾 NPU 的 AscendC/CCE 算子,并通过 `xlite_graph_config` 与 vLLM-Ascend 集成。xlite 将模型执行路径从 Python 中移出,并在并行流上运行相互独立的算子,从而降低主机侧开销,提升大模型 prefill 与 decode 阶段的利用率。

本镜像面向 **Atlas A2 / Ascend 910B** 构建,并内置经验证的 GLM-5.3-Flash xlite 基准测试所使用的完整软件栈:

| 组件 | 版本 / 修订号 |
|---|---|
| xlite | `0.2.0rc7` — GVirt `test` 分支 @ `f67cfb917a713f56e5c56984857a931c7a110164` |
| vLLM | `0.34.0` @ `62d4bc3c7e33b1b6c906e233e6af2d3506c482ca` |
| vLLM-Ascend | `0.34.0` @ `6b4d41666331194e442dc12344cdc7f335a4b4dd` |
| CANN | `9.2.1` |
| torch / torch_npu | `2.10.0` / `2.10.0.post7` |
| Python | `3.12` |
| 操作系统 | openEuler 24.03-LTS-SP4(`aarch64`) |

镜像默认设置 `XLITE_SPARSE_MLA=1`。开启该开关后,GLM-5 混合 KDA 稀疏 MLA 层在 prefill 和 decode 阶段均使用 xlite 的 `XliteOpSparseMLA` 算子。仅当您明确希望使用 `flash_mla_v2` 路径时才取消该设置。

## 支持的标签及对应 Dockerfile 链接

标签由 xlite 版本、vLLM-Ascend 版本以及软件栈版本组成,详情如下:

| 标签 | 当前状态 | 架构 |
|--|--|--|
|`0.2.0rc7-gf67cfb9-vllm_ascend0.34.0-torch_npu2.10.0.post7-cann9.2.1-python3.12-oe2403sp4`| xlite 0.2.0rc7(GVirt test 分支 `f67cfb9`),搭配 vLLM 0.34.0 + vLLM-Ascend 0.34.0、torch_npu 2.10.0.post7、CANN 9.2.1,基于 openEuler 24.03-LTS-SP4 | arm64 |

该标签对应 Dockerfile 位于 [openeuler/openeuler-docker-images](https://atomgit.com/openeuler/openeuler-docker-images) 仓库的 `AI/xlite` 目录下。

## 支持与反馈

- 请在 [openEuler SIG-Intelligence](https://www.openeuler.org/zh/sig/sig-intelligence) 社区报告问题并提问(邮件列表 <intelligence@openeuler.org>)。
- xlite 上游仓库:<https://atomgit.com/openeuler/GVirt>
- vLLM-Ascend 文档:<https://docs.vllm.ai/projects/ascend/>

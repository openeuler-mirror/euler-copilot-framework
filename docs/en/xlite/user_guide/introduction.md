# xlite | openEuler Container Image

## Maintenance Information

- openEuler official xlite Ascend container image

- Maintainer: [openEuler SIG-Intelligence](https://www.openeuler.org/zh/sig/sig-intelligence)

- Getting help: [openEuler SIG-Intelligence](https://www.openeuler.org/zh/sig/sig-intelligence) (mailing list <intelligence@openeuler.org>), [openEuler community](https://atomgit.com/openeuler/community)

## Overview

![xlite logo](images/logo.png)

The xlite container image is built on the [openEuler](https://repo.openeuler.org/) distribution. This repository is free to use and is not subject to per-user rate limits.

[xlite](https://atomgit.com/openeuler/GVirt) is the lightweight inference runtime frontend of GVirt. It provides C++ model graphs and AscendC/CCE operators for Ascend NPUs, and integrates with vLLM-Ascend via `xlite_graph_config`. xlite moves the model execution path out of Python and runs independent operators on parallel streams, reducing host-side overhead and improving utilization during the prefill and decode phases of large models.

This image is built for **Atlas A2 / Ascend 910B** and ships the complete software stack used by the validated GLM-5.3-Flash xlite benchmarks:

| Component | Version / Revision |
|---|---|
| xlite | `0.2.0rc7` — GVirt `test` branch @ `f67cfb917a713f56e5c56984857a931c7a110164` |
| vLLM | `0.34.0` @ `62d4bc3c7e33b1b6c906e233e6af2d3506c482ca` |
| vLLM-Ascend | `0.34.0` @ `6b4d41666331194e442dc12344cdc7f335a4b4dd` |
| CANN | `9.2.1` |
| torch / torch_npu | `2.10.0` / `2.10.0.post7` |
| Python | `3.12` |
| Operating system | openEuler 24.03-LTS-SP4 (`aarch64`) |

The image sets `XLITE_SPARSE_MLA=1` by default. With this switch enabled, the GLM-5 hybrid-KDA sparse MLA layers use xlite's `XliteOpSparseMLA` operator in both the prefill and decode phases. Unset it only if you explicitly want the `flash_mla_v2` path.

## Supported Tags and Dockerfile Links

Tags consist of the xlite version, the vLLM-Ascend version, and the software stack version, as follows:

| Tag | Current Status | Architecture |
|--|--|--|
|`0.2.0rc7-gf67cfb9-vllm_ascend0.34.0-torch_npu2.10.0.post7-cann9.2.1-python3.12-oe2403sp4`| xlite 0.2.0rc7 (GVirt test branch `f67cfb9`), with vLLM 0.34.0 + vLLM-Ascend 0.34.0, torch_npu 2.10.0.post7, CANN 9.2.1, based on openEuler 24.03-LTS-SP4 | arm64 |

Dockerfiles for these tags live under the `AI/xlite` directory of the [openeuler/openeuler-docker-images](https://atomgit.com/openeuler/openeuler-docker-images) repository.

## Support and Feedback

- Report issues and ask questions in the [openEuler SIG-Intelligence](https://www.openeuler.org/zh/sig/sig-intelligence) community (mailing list <intelligence@openeuler.org>).
- xlite upstream repository: <https://atomgit.com/openeuler/GVirt>
- vLLM-Ascend documentation: <https://docs.vllm.ai/projects/ascend/>

# 快速入门

## 快速开始 1:支持的设备

- Atlas A2 训练系列(Atlas 800T A2、Atlas 900 A2 PoD、Atlas 200T A2 Box16、Atlas 300T A2)
- Atlas 800I A2 推理系列(Atlas 800I A2)

本镜像针对 Ascend 910B 系列设备编译,**不**适用于 A3(`910C`)或 A5。A2 服务器为 `aarch64` 架构,镜像仅发布 `arm64` 版本。

启动容器之前,请确认宿主机已安装昇腾驱动和固件:

```bash
npu-smi info
ls /dev/davinci* /dev/davinci_manager /dev/devmm_svm /dev/hisi_hdc
```

## 快速开始 2:运行容器

```bash
export DEVICE=/dev/davinci0
export IMAGE=openeuler/xlite:0.2.0rc7-gf67cfb9-vllm_ascend0.34.0-torch_npu2.10.0.post7-cann9.2.1-python3.12-oe2403sp4

docker run --rm \
  --name xlite \
  --device $DEVICE \
  --device /dev/davinci_manager \
  --device /dev/devmm_svm \
  --device /dev/hisi_hdc \
  --shm-size=64g \
  -v /usr/local/dcmi:/usr/local/dcmi \
  -v /usr/local/bin/npu-smi:/usr/local/bin/npu-smi \
  -v /usr/local/Ascend/driver/lib64/:/usr/local/Ascend/driver/lib64/ \
  -v /usr/local/Ascend/driver/version.info:/usr/local/Ascend/driver/version.info \
  -v /etc/ascend_install.info:/etc/ascend_install.info \
  -p 8000:8000 \
  --entrypoint bash -it $IMAGE
```

`--shm-size=64g`:vLLM 多进程张量并行通过共享内存(`/dev/shm`)传输数据,容器默认共享内存(64M)不足会导致启动失败;也可改用 `--ipc=host`。

在容器内验证软件栈:

```bash
python3 -c "import torch, torch_npu, vllm, vllm_ascend, xlite; print('xlite', xlite.__version__); print('npu available:', torch.npu.is_available())"
python3 -c "import os; print('XLITE_SPARSE_MLA =', os.environ.get('XLITE_SPARSE_MLA'))"
```

`XLITE_SPARSE_MLA` 应输出 `1`。

## 快速开始 3:使用 xlite 与核隔离部署 GLM-5.3-Flash

镜像入口点为 `/workdir/msboost/start.sh`,默认命令为 `up`。直接执行 `docker run`(挂载与快速开始 2 相同,`--device` 需显式挂载全部 8 张 NPU)即可运行完整的已验证流程:

1. 在后台启动 `vllm serve` — TP8/DP1/EP8,xlite full 模式,`--enforce-eager`,默认开启 sleep mode 时分复用,不启用投机解码;
2. 轮询 `/health` 直至服务就绪;
3. 通过 `affinity_sched` 应用 msboost 核隔离,并打印最终的绑核结果。

```bash
docker run -d --name xlite \
  --device /dev/davinci0 \
  --device /dev/davinci1 \
  --device /dev/davinci2 \
  --device /dev/davinci3 \
  --device /dev/davinci4 \
  --device /dev/davinci5 \
  --device /dev/davinci6 \
  --device /dev/davinci7 \
  --shm-size=64g \
  -v /usr/local/Ascend/driver/lib64/:/usr/local/Ascend/driver/lib64/ \
  -v /data1/models:/data1/models:ro \
  -p 8000:8000 \
  $IMAGE
```

子命令 — 追加到 `docker run ... $IMAGE` 之后:

| 命令 | 动作 |
|---|---|
| `up`(默认) | 启动 vLLM,等待健康检查通过,应用核隔离 |
| `dry-run` | 仅打印亲和性调度结果,不实际应用 |
| `status` | 打印匹配进程的当前亲和性 |
| `verify` | 对每个 `VLLM::` 进程执行 `taskset -pc` |
| `restore` | 恢复进程/线程亲和性、irqbalance 以及 `kernel.numa_balancing` |

可通过环境变量覆盖:`MODEL_PATH`、`PORT`、`TP_SIZE`、`HEALTH_TIMEOUT`、`RESULT_DIR`、`RUN_ID`、`ASCEND_RT_VISIBLE_DEVICES`、`ENABLE_SLEEP_MODE`。具体的 `vllm serve` 启动参数位于镜像内的 `/workdir/msboost/start.sh`。

部署默认固定使用 8 卡:启动脚本导出 `ASCEND_RT_VISIBLE_DEVICES=0,1,2,3,4,5,6,7` 并运行 `--tensor-parallel-size 8`,因此镜像假定节点为完整的 8 NPU A2 服务器,`docker run` 需挂载全部 8 个 `/dev/davinci*` 设备。在卡数不足的节点上,需同步缩减 `--device` 映射,并覆盖 `ASCEND_RT_VISIBLE_DEVICES` 与 `TP_SIZE`(例如 `2`);msboost 亲和性调度方案仍硬编码为 TP8 进程布局,当 `TP_SIZE != 8` 时会自动跳过。

sleep mode(时分复用)默认开启:`start.sh` 以 `--enable-sleep-mode` 启动 `vllm serve` 并设置 `VLLM_SERVER_DEV_MODE=1` 暴露管理端点(设 `ENABLE_SLEEP_MODE=0` 可关闭)。服务运行期间可通过管理端点释放 NPU 显存供其他任务使用,之后再唤醒恢复:

```bash
curl -X POST "http://127.0.0.1:8000/sleep?level=1"   # 权重卸载到主机内存,丢弃 KV cache
curl -X GET  "http://127.0.0.1:8000/is_sleeping"     # 查询休眠状态
curl -X POST "http://127.0.0.1:8000/wake_up"         # 唤醒恢复服务
```

level 1 将权重保留在主机内存,唤醒快,适合同一模型反复时分复用(需保证主机内存可容纳权重);level 2 同时丢弃权重,适合切换/更新模型。管理端点仅限运维使用,请勿将 8000 端口直接暴露公网。

在 192 核 A2 服务器上执行 `up` 后的预期绑核结果:

| 进程 | CPU |
|---|---|
| `VLLM::EngineCore` + `Worker_TP0/TP1` | 0-23 |
| `Worker_TP2/TP3` | 24-47 |
| `Worker_TP4/TP5` | 48-71 |
| `Worker_TP6/TP7` | 72-95 |
| 后台进程 | 96-191 |

调度完成后,vLLM 的内存页会迁移到目标 NUMA 节点(`migratepages`),并禁用 `kernel.numa_balancing`;脚本退出后内核会保持该绑核状态。服务日志与进程号保存在 `/workspace/bench_results/<RUN_ID>/` 中。

### 在容器内手动启动 vLLM

`start.sh` 仅提供上文列出的固定参数与环境变量,不支持透传任意 `vllm serve` 参数(如 `--additional-config`、`--speculative-config`)。如需调整启动参数,请在容器内手动执行 `vllm serve`,以下命令与经验证的启动参数一致:

```bash
export MODEL_PATH=/data1/models/GLM-5.3-Flash-w8a8
export ASCEND_RT_VISIBLE_DEVICES=0,1,2,3,4,5,6,7
export VLLM_SERVER_DEV_MODE=1   # 暴露 /sleep /wake_up 管理端点

vllm serve "$MODEL_PATH" \
    --host 0.0.0.0 \
    --port 8000 \
    --served-model-name glm \
    --data-parallel-size 1 \
    --tensor-parallel-size 8 \
    --enable-expert-parallel \
    --enforce-eager \
    --seed 1024 \
    --quantization ascend \
    --trust-remote-code \
    --max-model-len 81920 \
    --max-num-seqs 64 \
    --max-num-batched-tokens 8192 \
    --gpu-memory-utilization 0.92 \
    --kv-cache-dtype bfloat16 \
    --block-size 128 \
    --enable-chunked-prefill \
    --async-scheduling \
    --enable-sleep-mode \
    --api-server-count 1 \
    --additional-config '{"xlite_graph_config":{"enabled":true,"full_mode":true}}'
```

`--additional-config` 开启 xlite full 模式,手动启动时必须显式携带,否则 xlite 不会生效。不需要时分复用时,去掉 `--enable-sleep-mode` 与 `VLLM_SERVER_DEV_MODE` 即可。

注意事项:

- `--additional-config '{"xlite_graph_config":{"enabled":true,"full_mode":true}}'` 用于开启 xlite 模型执行。入口脚本 `start.sh` 已默认携带该参数,上文 `up` 流程即运行于 xlite full 模式;但 vLLM 不会隐式启用该配置,手动执行 `vllm serve` 时必须显式添加(见[上文示例](#在容器内手动启动-vllm))。
- 镜像设置了 `XLITE_SPARSE_MLA=1`。将其设为 `0` 会使 GLM-5 稀疏 MLA 改走 `flash_mla_v2` 路径。
- 对于短上下文或非 GLM-5 模型,建议先不带 `xlite_graph_config` 启动,待模型原生运行正常后再启用 xlite。

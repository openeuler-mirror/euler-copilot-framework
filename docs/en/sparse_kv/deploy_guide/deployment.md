# Sparse KV Offload Deployment Guide

## 1. Overview

Deploy **PD-disaggregated** inference on Ascend A3 and enable **Sparse KV Offload** on Decode (optional **small-packet aggregation**). Applies to DeepSeek-V3.2 and other DSA / SFA models with `index_topk`.

- **Sparse KV Offload**: full Decode KV in Host DDR (MemFabric SHARED); NPU keeps Indexer + top-K hot buffer and performs H2D onload on miss. Prefill may use Layerwise (memcache) to save HBM; P→D writes Decode Host pool via `SfaRemoteD2HConnector`.
- **Small-packet aggregation (optional)**: on the eager path, TP0 packs then one H2D, then broadcast/scatter, cutting discrete small-DMA overhead. Code is on a private branch, **not merged** into official v0.26.0rc1; prefer official `releases/v0.26.0rc`. Private repo: <https://github.com/zd1204/vllm-ascend/tree/group_aggregation_cpu>
- **Components**: vLLM / vLLM-Ascend, MemFabric, MemCache (P only), PD Proxy.

Community docs: <https://docs.vllm.ai/projects/ascend/en/latest/user_guide/feature_guide/layerwise_and_sparse_kv_cache_offloading.html>

## 2. Environment Preparation

| KEY | VALUE |
| --- | ----- |
| Servers | Recommend 2 Ascend A3 (one P, one D) |
| OS | openEuler (matched to the image) |
| Container image | `quay.io/ascend/vllm-ascend:v0.26.0rc1-a3-openeuler` |
| vLLM / vLLM-Ascend | `releases/v0.26.0` / official `releases/v0.26.0rc` (optional private `group_aggregation_cpu` for aggregation) |
| MemFabric / MemCache | `release/1.2` (MemCache on P only) |
| Model example | `/data/models/DeepSeek-V3.2-W8A8` |

P and D must be mutually reachable. Examples use P=`10.0.1.10`, D=`10.0.1.11`. Set `nic_name` / `local_ip` from `ip addr` **outside** the container.

## 3. Deployment

### 3.1 Start Containers (P and D)

Use `--network=host`; adjust `-v /nvme1n1:/data` as needed; add/remove `--device /dev/davinci*` for the NPU count.

```shell
docker run \
  --ipc=host \
  -u 0 \
  --name vllm-offloading-test \
  --privileged \
  --network=host \
  --device /dev/davinci0 \
  --device /dev/davinci1 \
  --device /dev/davinci2 \
  --device /dev/davinci3 \
  --device /dev/davinci4 \
  --device /dev/davinci5 \
  --device /dev/davinci6 \
  --device /dev/davinci7 \
  --device /dev/davinci8 \
  --device /dev/davinci9 \
  --device /dev/davinci10 \
  --device /dev/davinci11 \
  --device /dev/davinci12 \
  --device /dev/davinci13 \
  --device /dev/davinci14 \
  --device /dev/davinci15 \
  --device=/dev/davinci_manager \
  --device=/dev/devmm_svm \
  --device=/dev/hisi_hdc \
  -v /usr/local/Ascend/driver:/usr/local/Ascend/driver \
  -v /usr/local/Ascend/add-ons/:/usr/local/Ascend/add-ons/ \
  -v /usr/local/sbin/npu-smi:/usr/local/sbin/npu-smi \
  -v /usr/local/sbin/:/usr/local/sbin/ \
  -v /var/log/npu/conf/slog/slog.conf:/var/log/npu/conf/slog/slog.conf \
  -v /var/log/npu/slog/:/var/log/npu/slog \
  -v /var/log/npu/profiling/:/var/log/npu/profiling \
  -v /var/log/npu/dump/:/var/log/npu/dump \
  -v /usr/local/Ascend/driver/tools/hccn_tool:/usr/local/Ascend/driver/tools/hccn_tool \
  -v /nvme1n1:/data \
  -e GIT_SSL_NO_VERIFY=true \
  -dit \
  quay.io/ascend/vllm-ascend:v0.26.0rc1-a3-openeuler \
  bash
```

### 3.2 Build and Install Dependencies (P and D; MemCache on P only)

```shell
pip uninstall -y vllm
pip uninstall -y vllm-ascend

# vLLM
git clone https://gh-proxy.org/https://github.com/vllm-project/vllm.git -b releases/v0.26.0
pip install setuptools_rust
cd vllm/
VLLM_TARGET_DEVICE=empty pip install -v -e . --no-build-isolation -i https://mirrors.tuna.tsinghua.edu.cn/pypi/web/simple
pip install matplotlib msguard openpyxl tzdata -i https://mirrors.tuna.tsinghua.edu.cn/pypi/web/simple
cd ..

# vLLM-Ascend (official; no aggregation — see Section 4)
git clone https://gh-proxy.org/https://github.com/vllm-project/vllm-ascend.git -b releases/v0.26.0rc
cd vllm-ascend/
pip install -i https://mirrors.tuna.tsinghua.edu.cn/pypi/web/simple \
  --trusted-host mirrors.huaweicloud.com \
  --extra-index-url https://mirrors.huaweicloud.com/ascend/repos/pypi \
  -v -e .
cd ..

# MemFabric
pip uninstall -y memfabric_hybrid
git clone https://gitcode.com/Ascend/memfabric_hybrid.git -b release/1.2
cd memfabric_hybrid/
bash script/build_and_pack_run.sh
bash output/memfabric_hybrid-1.2.1_linux_aarch64.run
cd ..

# MemCache (P only)
pip uninstall -y memcache_hybrid
git clone https://gitcode.com/Ascend/memcache.git -b release/1.2
cd memcache/
git submodule init
git submodule update
cd 3rdparty/
rm -rf memfabric_hybrid
git clone https://gitcode.com/Ascend/memfabric_hybrid.git -b release/1.2
cd ..
bash script/build_and_pack_run.sh
bash output/memcache_hybrid-1.2.0_linux_aarch64.run
cd ..
```

On P, edit `/usr/local/memcache_hybrid/latest/config/mmc-local.conf`:

| Config item | Recommended value |
| ------ | ------ |
| `ock.mmc.local_service.protocol` | `host_shm` |
| `ock.mmc.local_service.dram.size` | `10G` (adjust to host memory) |

### 3.3 Environment Variables (P and D)

Append to `~/.bashrc` (set `nic_name` / `local_ip`; match `MEMFABRIC_HYBRID_EXTEND_LIB_PATH` to the installed version), then `source ~/.bashrc`:

```shell
nic_name="xxxxxx"   # from ip addr outside the container
local_ip=x.x.x.x

export HCCL_IF_IP=$local_ip
export HCCL_IF_BASE_PORT=50000
export GLOO_SOCKET_IFNAME=$nic_name
export TP_SOCKET_IFNAME=$nic_name
export HCCL_SOCKET_IFNAME=$nic_name
export HCCL_BUFFSIZE=400
export HCCL_OP_EXPANSION_MODE="AIV"

export VLLM_EXECUTE_MODEL_TIMEOUT_SECONDS=3000
export OMP_PROC_BIND=false
export OMP_NUM_THREADS=1
export VLLM_USE_V1=1
export VLLM_WORKER_MULTIPROC_METHOD=spawn

source /usr/local/memfabric_hybrid/set_env.sh
export MMC_LOCAL_CONFIG_PATH=/usr/local/memcache_hybrid/latest/config/mmc-local.conf
export MEMFABRIC_HYBRID_EXTEND_LIB_PATH=/usr/local/memfabric_hybrid/1.2.1/aarch64-linux/lib64
export PYTHONHASHSEED=0
```

### 3.4 Start MemCache Meta (P only)

```shell
mkdir -p /workdir
cd /workdir
```

Create `start_meta.sh`:

```shell
#!/bin/bash
source /usr/local/memcache_hybrid/set_env.sh
source /usr/local/memfabric_hybrid/set_env.sh
export MMC_META_CONFIG_PATH=/usr/local/memcache_hybrid/latest/config/mmc-meta.conf
python -c "from memcache_hybrid import MetaService; MetaService.main()"
```

```shell
chmod +x ./start_meta.sh
nohup ./start_meta.sh 2>&1 &
```

### 3.5 Start Prefill (P)

Match `--tensor-parallel-size` to the NPU count; ports must match the proxy. `SfaRemoteD2HConnector` writes the Decode Host pool; `AscendStoreConnector` + `use_layerwise` enables Prefill Layerwise.

```shell
vllm serve /data/models/DeepSeek-V3.2-W8A8 \
  --host 0.0.0.0 \
  --port 29180 \
  --tensor-parallel-size 16 \
  --served-model-name deepseek-v3.2 \
  --max-num-seqs 4 \
  --block-size 128 \
  --max-model-len 132096 \
  --trust-remote-code \
  --gpu-memory-utilization 0.95 \
  --quantization ascend \
  --enable-chunked-prefill \
  --max-num-batched-tokens 1024 \
  --enable-prefix-caching \
  --enable-expert-parallel \
  --speculative-config '{"method": "mtp", "num_speculative_tokens": 3}' \
  --kv-transfer-config '{
    "kv_connector": "MultiConnector",
    "kv_role": "kv_producer",
    "kv_connector_extra_config": {
      "connectors": [
        {
          "kv_connector": "SfaRemoteD2HConnector",
          "kv_role": "kv_producer",
          "kv_connector_extra_config": {
            "transfer_backend": "memfabric"
          }
        },
        {
          "kv_connector": "AscendStoreConnector",
          "kv_role": "kv_producer",
          "kv_connector_extra_config": {
            "backend": "memcache",
            "use_layerwise": true,
            "layerwise_num_shared_buffers": 3,
            "layerwise_independent_layers": [0]
          }
        }
      ]
    }
  }' \
  --safetensors-load-strategy 'prefetch' \
  --additional-config '{
    "enable_mlapo": false
  }'
```

### 3.6 Start Decode (D, with Sparse KV Offload)

- `kv_role: kv_consumer`; `sparse_kv_offload_config.enabled: true`
- `topk_buffer_size` ≥ `index_topk` and divisible by `block_size` (often `2 * index_topk`)
- `dram_size_per_dp_GB` must hold the full KV for that DP; illegal configs fail at start/runtime

```shell
vllm serve /data/models/DeepSeek-V3.2-W8A8 \
  --host 0.0.0.0 \
  --port 29181 \
  --tensor-parallel-size 16 \
  --served-model-name deepseek-v3.2 \
  --max-num-seqs 4 \
  --block-size 128 \
  --max-model-len 132096 \
  --trust-remote-code \
  --gpu-memory-utilization 0.95 \
  --quantization ascend \
  --enable-chunked-prefill \
  --max-num-batched-tokens 120 \
  --no-enable-prefix-caching \
  --enable-expert-parallel \
  --speculative-config '{"method": "mtp", "num_speculative_tokens": 3}' \
  --compilation-config '{"cudagraph_mode":"FULL_DECODE_ONLY"}' \
  --kv-transfer-config '{
    "kv_connector": "SfaRemoteD2HConnector",
    "kv_role": "kv_consumer",
    "kv_port": 20050,
    "kv_connector_extra_config": {
      "transfer_backend": "memfabric",
      "use_layerwise": true
    }
  }' \
  --safetensors-load-strategy 'prefetch' \
  --additional-config '{
    "enable_mlapo": false,
    "sparse_kv_offload_config": {
      "enabled": true,
      "topk_buffer_size": 4096,
      "dram_size_per_dp_GB": 512
    }
  }'
```

### 3.7 PD Proxy (P container) and Benchmark

Clients use `http://<P_IP>:21600`. Long sequences (e.g. >64K / 128K) show Offload benefits better; watch `tpot` and throughput.

```shell
cd /workspace/vllm-ascend/examples/disaggregated_prefill_v1
# If the source lives elsewhere, use the examples path under your actual vllm-ascend tree

python load_balance_proxy_layerwise_server_example.py \
    --host 10.0.1.10 \
    --port 21600 \
    --prefiller-hosts 10.0.1.10 \
    --prefiller-ports 29180 \
    --decoder-hosts 10.0.1.11 \
    --decoder-ports 29181
```

```shell
vllm bench serve \
  --backend openai \
  --base-url http://10.0.1.10:21600 \
  --endpoint /v1/completions \
  --model deepseek-v3.2 \
  --tokenizer /data/models/DeepSeek-V3.2-W8A8 \
  --trust-remote-code \
  --skip-chat-template \
  --dataset-name custom \
  --dataset-path long_prompts99/prompts_128k_8_prefix_cache99.jsonl \
  --percentile-metrics ttft,tpot \
  --metric-percentiles 0,50,90,99,100 \
  --custom-output-len 1024 \
  --num-prompts 1 \
  --max-concurrency 1 \
  --ignore-eos \
  --temperature 0
```

### 3.8 Constraints

1. Only sparse attention with `index_topk`; no compress ratio, CP, PP, or Model Runner V2 (current implementation).
2. Production path is PD Decode (`kv_consumer`).
3. MemCache Meta / `mmc-local.conf` on P only; D focuses on MemFabric + Sparse Offload.

## 4. Small-Packet Aggregation (Optional)

Layers on Decode Sparse Offload onload. Official v0.26.0rc1 does **not** include it; use: <https://github.com/zd1204/vllm-ascend/tree/group_aggregation_cpu>

```shell
pip uninstall -y vllm-ascend

# Optionally prefix with https://gh-proxy.org/ in China
git clone https://github.com/zd1204/vllm-ascend.git -b group_aggregation_cpu
cd vllm-ascend/
pip install -i https://mirrors.tuna.tsinghua.edu.cn/pypi/web/simple \
  --trusted-host mirrors.huaweicloud.com \
  --extra-index-url https://mirrors.huaweicloud.com/ascend/repos/pypi \
  -v -e .
cd ..
```

Before starting Decode:

```shell
export VLLM_ASCEND_ENABLE_CPU_GATHER_H2D=1
export VLLM_ASCEND_CPU_GATHER_THREADS=4
export VLLM_ASCEND_CPU_GATHER_BUFFER_BYTES=8388608
```

Disable:

```shell
export VLLM_ASCEND_ENABLE_CPU_GATHER_H2D=0
```

Then start Decode as in 3.6 (Offload required) and proxy/bench as in 3.7. For A/B, only toggle env vars and restart Decode.

Notes: Decode only; multi-TP: TP0 pack+H2D then broadcast; pack failure falls back to discrete sparse_copy; **eager-only** (ACL Graph falls back to discrete path); env vars alone on the official package do nothing. `VLLM_ASCEND_CPU_GATHER_THREADS` recommend 4 or 8; `VLLM_ASCEND_CPU_GATHER_BUFFER_BYTES` is the packed lower bound (default 8 MiB).

## 5. Mooncake Baseline (Optional)

Without MemFabric Sparse Offload, use Mooncake Layerwise as a baseline (no `sparse_kv_offload_config` on P/D). Keep other flags as in 3.5 / 3.6; replace only `--kv-transfer-config`. Proxy and bench same as 3.7.

**Prefill:**

```shell
  --kv-transfer-config '{
    "kv_connector": "MooncakeLayerwiseConnector",
    "kv_role": "kv_producer",
    "kv_port": 25000,
    "kv_connector_extra_config": {
      "prefill": {"dp_size": 1, "tp_size": 16},
      "decode": {"dp_size": 1, "tp_size": 16}
    }
  }'
```

**Decode:**

```shell
  --kv-transfer-config '{
    "kv_connector": "MooncakeLayerwiseConnector",
    "kv_role": "kv_consumer",
    "kv_port": 26000,
    "kv_connector_extra_config": {
      "prefill": {"dp_size": 1, "tp_size": 16},
      "decode": {"dp_size": 1, "tp_size": 16}
    }
  }'
```

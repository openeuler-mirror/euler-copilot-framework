# Quick Start

## Quick Start 1: Supported Devices

- Atlas A2 training series (Atlas 800T A2, Atlas 900 A2 PoD, Atlas 200T A2 Box16, Atlas 300T A2)
- Atlas 800I A2 inference series (Atlas 800I A2)

This image is compiled for Ascend 910B-series devices and is **not** suitable for A3 (`910C`) or A5. A2 servers are `aarch64`, and the image is published for `arm64` only.

Before starting a container, confirm that the Ascend driver and firmware are installed on the host:

```bash
npu-smi info
ls /dev/davinci* /dev/davinci_manager /dev/devmm_svm /dev/hisi_hdc
```

## Quick Start 2: Running the Container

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

`--shm-size=64g`: vLLM multi-process tensor parallelism transfers data via shared memory (`/dev/shm`); the default container limit (64M) is too small and can cause startup failures. `--ipc=host` is an alternative.

Verify the software stack inside the container:

```bash
python3 -c "import torch, torch_npu, vllm, vllm_ascend, xlite; print('xlite', xlite.__version__); print('npu available:', torch.npu.is_available())"
python3 -c "import os; print('XLITE_SPARSE_MLA =', os.environ.get('XLITE_SPARSE_MLA'))"
```

`XLITE_SPARSE_MLA` should print `1`.

## Quick Start 3: Deploying GLM-5.3-Flash with xlite and Core Isolation

The image entrypoint is `/workdir/msboost/start.sh`, with a default command of `up`. Running `docker run` directly (same mounts as Quick Start 2; `--device` must explicitly map all 8 NPUs) executes the complete validated workflow:

1. Start `vllm serve` in the background — TP8/DP1/EP8, xlite full mode, `--enforce-eager`, sleep mode (time-division NPU memory reuse) enabled, speculative decoding disabled;
2. Poll `/health` until the service is ready;
3. Apply msboost core isolation via `affinity_sched` and print the final affinity result.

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

Subcommands — appended after `docker run ... $IMAGE`:

| Command | Action |
|---|---|
| `up` (default) | Start vLLM, wait for the health check to pass, apply core isolation |
| `dry-run` | Only print the affinity scheduling result, without applying it |
| `status` | Print the current affinity of matching processes |
| `verify` | Run `taskset -pc` for each `VLLM::` process |
| `restore` | Restore process/thread affinity, irqbalance, and `kernel.numa_balancing` |

You can override behavior via environment variables: `MODEL_PATH`, `PORT`, `TP_SIZE`, `HEALTH_TIMEOUT`, `RESULT_DIR`, `RUN_ID`, `ASCEND_RT_VISIBLE_DEVICES`, `ENABLE_SLEEP_MODE`. The exact `vllm serve` launch arguments are located in `/workdir/msboost/start.sh` inside the image.

Deployment is pinned to 8 cards by default: the startup script exports `ASCEND_RT_VISIBLE_DEVICES=0,1,2,3,4,5,6,7` and runs `--tensor-parallel-size 8`, so the image assumes a full 8-NPU A2 server and the `docker run` command must map all 8 `/dev/davinci*` devices. On nodes with fewer cards, shrink the `--device` mappings accordingly and override both `ASCEND_RT_VISIBLE_DEVICES` and `TP_SIZE` (for example, `2`); the msboost affinity scheduling scheme remains hard-coded for a TP8 process layout and is skipped automatically when `TP_SIZE != 8`.

Sleep mode (time-division NPU memory reuse) is on by default: `start.sh` launches `vllm serve` with `--enable-sleep-mode` and sets `VLLM_SERVER_DEV_MODE=1` (set `ENABLE_SLEEP_MODE=0` to disable). While serving, release NPU memory for other workloads and resume later via the dev-mode endpoints:

```bash
curl -X POST "http://127.0.0.1:8000/sleep?level=1"   # offload weights to host RAM, discard KV cache
curl -X GET  "http://127.0.0.1:8000/is_sleeping"     # check state
curl -X POST "http://127.0.0.1:8000/wake_up"         # resume serving
```

Level 1 keeps the weights in host memory for a fast wake-up with the same model (ensure the host has enough RAM to hold them); level 2 also discards the weights, for switching or updating the model. These endpoints are for administrative use only — do not expose port 8000 publicly when relying on them.

Expected affinity after running `up` on a 192-core A2 server:

| Process | CPU |
|---|---|
| `VLLM::EngineCore` + `Worker_TP0/TP1` | 0-23 |
| `Worker_TP2/TP3` | 24-47 |
| `Worker_TP4/TP5` | 48-71 |
| `Worker_TP6/TP7` | 72-95 |
| Background processes | 96-191 |

After scheduling completes, vLLM's memory pages are migrated to the target NUMA nodes (`migratepages`), and `kernel.numa_balancing` is disabled; the kernel keeps this affinity after the script exits. Service logs and PIDs are stored in `/workspace/bench_results/<RUN_ID>/`.

### Starting vLLM Manually Inside the Container

`start.sh` exposes only the fixed arguments and environment variables listed above; it does not pass through arbitrary `vllm serve` arguments (such as `--additional-config` or `--speculative-config`). To change the launch arguments, run `vllm serve` manually inside the container — the command below matches the validated launch arguments:

```bash
export MODEL_PATH=/data1/models/GLM-5.3-Flash-w8a8
export ASCEND_RT_VISIBLE_DEVICES=0,1,2,3,4,5,6,7
export VLLM_SERVER_DEV_MODE=1   # expose the /sleep /wake_up admin endpoints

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

`--additional-config` enables xlite full mode and must be passed explicitly on manual startup, otherwise xlite stays off. To disable sleep mode, drop `--enable-sleep-mode` and `VLLM_SERVER_DEV_MODE`.

Notes:

- `--additional-config '{"xlite_graph_config":{"enabled":true,"full_mode":true}}'` enables xlite model execution. The entrypoint `start.sh` already passes this argument, so the `up` flow above runs in xlite full mode; vLLM never enables it implicitly — when running `vllm serve` by hand, add it explicitly (see [the example above](#starting-vllm-manually-inside-the-container)).
- The image sets `XLITE_SPARSE_MLA=1`. Setting it to `0` makes GLM-5 sparse MLA take the `flash_mla_v2` path.
- For short contexts or non-GLM-5 models, start without `xlite_graph_config` first, and enable xlite once the model runs correctly in its native path.

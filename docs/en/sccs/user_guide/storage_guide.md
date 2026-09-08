# Storage Backend User Guide

## Overview

SCCS separates "context management" from "where originals are kept": the model sees only summaries and REF_IDs, while originals are written into the Storage backend. The integration framework and storage backend are independent of each other; replacing the backend requires no changes to the upper-layer agent logic, and the REF protocol stays the same.

All backends implement the same minimal protocol:

```python
class Storage(Protocol):
    def setex(self, key: str, ttl_seconds: int, value: str) -> None: ...
    def get(self, key: str) -> str | None: ...
    def delete(self, key: str) -> None: ...
```

## Backend Selection

- Table 1 SCCS storage backend comparison

| Backend | Data location | Sharing scope | Applicable scenario | Verification status |
| ---- | -------- | -------- | -------- | -------- |
| InMemoryStorage | Python process memory | Single process | Default value, development and testing | Verified |
| FileBackedStorage | In-memory cache + local files | Single machine | Single-machine persistence, recovery after process restart | Verified |
| RedisStorage | Redis value | Cross-process, cross-node | General cluster sharing | Code supported, not field-tested |
| UBSMemoryStorage | UBS Memory payload + separate metadata | Nodes within a Lingqu region | Sharing large payloads in UB environments | Code supported, not field-tested |

> [!NOTE]Note:
>
> The default `SccsConfig()` creates a dedicated in-memory backend: different processes cannot restore REFs created by each other, and data is lost when the process exits. Cross-process or cross-node scenarios must use the Redis or UBS Memory backend.

## Memory Backend (memory)

The default backend; no configuration required:

```python
from sccs.core.config import SccsConfig

cfg = SccsConfig(compress_threshold=3000)
```

An optional capacity limit `InMemoryStorage(max_entries=N)` is available: when exceeded, expired entries are cleaned first, then the oldest entries are evicted in insertion order (not LRU), to prevent memory leaks in long-running processes. It is disabled by default.

## File Backend (fs)

Data is persisted to disk and survives process restarts:

```python
from sccs.core.config import SccsConfig

cfg = SccsConfig.from_backend(
    "fs:./sccs-cache",
    compress_threshold=3000,
    ttl_seconds=3600,   # keep for 1 hour
)
```

Reliability features:

- **Atomic writes**: temp file + `os.replace`; a crash never leaves half-written files.
- **Error exposure**: write failures are logged and counted in `persist_error_count` (errors are not thrown to callers).
- **Manual cleanup**: `sweep()` cleans expired files and leftover temp files; `close()` / `flush()` lifecycle management is provided.
- **Applicability**: one writer process per machine; for multi-process / multi-node sharing, use the Redis or UBS Memory backend.

## Redis Backend

Cross-process and cross-node sharing:

```python
from sccs.core.config import SccsConfig
from sccs.core.storage import RedisStorage

storage = RedisStorage.from_url(
    "redis://127.0.0.1:6379/0",
    decode_responses=True,
)

config = SccsConfig(
    storage=storage,
    compress_threshold=3000,
    summary_max_chars=300,
)
```

Or select it directly via a configuration string: `SccsConfig.from_backend("redis://127.0.0.1:6379/0")`. The optional dependency `pip install sccs[redis]` is required.

> [!NOTE]Note:
>
> The Redis backend code is implemented but has not been field-tested in a real cluster environment. Before production use, validate the compression / restoration pipeline in the target environment first.

## UBS Memory Backend

UBS Memory is the cross-node memory pool capability provided by openEuler Lingqu (UnifiedBus). The SCCS UBS Memory backend separates the control plane from the data plane:

```text
Redis / KV metadata:                UBS Memory:
  ctx:<ref_id> ->                     object name ->
    region, object name,                header + full payload
    size, checksum, expires_at
```

### Integration Example

```python
from sccs.core.config import SccsConfig
from sccs.core.storage import RedisStorage
from sccs.ubsmem import NativeUBSMemoryBinding, UBSMemoryStorage

metadata = RedisStorage.from_url(
    "redis://127.0.0.1:6379/0",
    decode_responses=True,
)

storage = UBSMemoryStorage(
    region_name="default",
    metadata_storage=metadata,
    binding=NativeUBSMemoryBinding("./build/ubsmem/libsccs_ubsmem.so"),
    fallback_on_error=False,
)

config = SccsConfig(storage=storage, compress_threshold=3000)
```

> [!NOTE]Caution:
>
> 1. In real Lingqu environments, `NativeUBSMemoryBinding` must be passed explicitly. Without a binding, `UBSMemoryStorage` defaults to an in-process mock that can only validate the protocol, not prove real UB usage.
> 2. Formal acceptance should keep `fallback_on_error=False`; otherwise errors silently degrade and you cannot prove the data was actually written to UBS.
> 3. UBS object names should be kept within 47 characters, using only letters, digits, and underscores.
> 4. The current implementation allocates/maps/unmaps per object with a minimum allocation and alignment of 4 MiB; expired metadata does not automatically free UBS objects, and cleanup relies on read-time expiry checks and explicit cleanup.

### Building the Native Bridge

An ordinary development machine can build the fallback ABI (actual calls return UBS unavailable):

```bash
cmake -S native/ubsmem -B build/ubsmem
cmake --build build/ubsmem
```

Lingqu / openEuler nodes use the real SDK:

```bash
cmake -S native/ubsmem -B build/ubsmem \
  -DSCCS_WITH_UBSMEM=ON \
  -DUBSMEM_PREFIX=/usr/local/ubs_mem

cmake --build build/ubsmem
```

For the complete UBS environment checks, single-node smoke tests, and cross-process / cross-node verification steps, see `python_sdk/docs/guides/ubs-memory-quickstart.md` and `python_sdk/docs/test/ubs-memory-validation-manual.md` in the source repository.

## TTL Notes

- `SccsConfig.ttl_seconds` defaults to 86400 seconds (1 day) and is passed through the adapter chain to the compression-time `setex`.
- The OpenClaw plugin counterpart is `ttlSeconds`, also defaulting to 86400.
- Once the original expires, the REF cannot be restored and the model receives a missing result; set the retention period according to the task duration.
- Expiration behavior differs per backend: memory / Redis rely on their own TTL mechanisms; the file backend relies on `sweep()` or read-time cleanup; UBS objects mainly rely on read-time expiry checks and explicit cleanup, with no standalone background sweeper.

## Benefit Measurement Notes

SCCS benefits and storage backend benefits must be measured separately:

- **SCCS benefits** focus on the model input side: prompt tokens before and after compression, cumulative offloaded volume per round, net savings after each REF is read back once, cost differences between cached and uncached input, and whether the task success rate drops.
- **Backend benefits** focus on the storage side: whether payloads are truly written to the target backend, whether fallback_count is 0, whether the same REF can be restored across processes / nodes, and latency and resource usage compared with the disk baseline.

Replacing the storage backend does not further reduce model tokens; it optimizes the sharing and access path of the offloaded payloads.

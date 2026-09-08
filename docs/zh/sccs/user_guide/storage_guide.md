# 存储后端使用指南

## 概述

SCCS 将"上下文管理"和"原文存放位置"分离：模型侧只看到摘要和 REF_ID，原文写入 Storage 后端。接入框架与存储后端相互独立，替换后端不需要修改上层 Agent 逻辑，REF 协议保持不变。

所有后端实现统一的最小协议：

```python
class Storage(Protocol):
    def setex(self, key: str, ttl_seconds: int, value: str) -> None: ...
    def get(self, key: str) -> str | None: ...
    def delete(self, key: str) -> None: ...
```

## 后端选型

- 表 1 SCCS 存储后端对比

| 后端 | 数据位置 | 共享范围 | 适用场景 | 验证状态 |
| ---- | -------- | -------- | -------- | -------- |
| InMemoryStorage | Python 进程内存 | 单进程 | 默认值、开发测试 | 已验证 |
| FileBackedStorage | 内存缓存 + 本机文件 | 单机 | 单机持久化、进程重启后恢复 | 已验证 |
| RedisStorage | Redis value | 跨进程、跨节点 | 普通集群共享 | 代码支持，未实测 |
| UBSMemoryStorage | UBS Memory payload + 独立 metadata | 灵衢 region 内节点 | UB 环境共享大 payload | 代码支持，未实测 |

> **说明**
>
> 默认 `SccsConfig()` 创建独立内存后端：不同进程之间不能恢复彼此创建的 REF，进程退出后数据丢失。跨进程或跨节点场景必须使用 Redis 或 UBS Memory 后端。

## 内存后端（memory）

默认后端，无需任何配置：

```python
from sccs.core.config import SccsConfig

cfg = SccsConfig(compress_threshold=3000)
```

可选容量上限 `InMemoryStorage(max_entries=N)`：超限时先清理过期项、再按插入序淘汰最旧（非 LRU），用于长驻进程防内存泄漏。默认关闭。

## 文件后端（fs）

数据落磁盘，进程重启后可恢复：

```python
from sccs.core.config import SccsConfig

cfg = SccsConfig.from_backend(
    "fs:./sccs-cache",
    compress_threshold=3000,
    ttl_seconds=3600,   # 保留 1 小时
)
```

可靠性特性：

- **原子写**：临时文件 + `os.replace`，崩溃不会留下半个文件。
- **错误暴露**：写盘失败记日志并累计 `persist_error_count`（错误不向调用方抛出）。
- **手动清理**：`sweep()` 清理过期文件与残留临时文件；提供 `close()` / `flush()` 生命周期管理。
- **适用边界**：单机单进程主写；多进程 / 多节点共享请使用 Redis 或 UBS Memory 后端。

## Redis 后端

跨进程、跨节点共享：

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

或直接使用配置字符串：`SccsConfig.from_backend("redis://127.0.0.1:6379/0")`。需安装可选依赖 `pip install sccs[redis]`。

> **说明**
>
> Redis 后端代码已实现，尚未在真实集群环境实测。生产使用前请先在目标环境完成压缩 / 恢复链路验证。

## UBS Memory 后端

UBS Memory 是 openEuler 灵衢（UnifiedBus）提供的跨节点内存池能力。SCCS 的 UBS Memory 后端将控制面和数据面分开：

```text
Redis / KV metadata:                UBS Memory:
  ctx:<ref_id> ->                     object name ->
    region, object name,                header + 完整 payload
    size, checksum, expires_at
```

### 接入示例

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

> **注意**
>
> 1. 真实灵衢环境必须显式传入 `NativeUBSMemoryBinding`。不传 binding 时默认使用进程内 mock，只能验证协议，不能证明使用了 UB。
> 2. 正式验收应保持 `fallback_on_error=False`，否则出错时会静默降级，无法证明数据真正写入 UBS。
> 3. UBS object 名称长度建议控制在 47 个字符以内，只使用字母、数字和下划线。
> 4. 当前实现按对象 allocate / map / unmap，最小分配与对齐均为 4 MiB；元数据过期不会自动释放 UBS 对象，依赖读取时过期清理与显式清理。

### 原生桥接编译

普通开发机可以编译 fallback ABI（实际调用返回 UBS unavailable）：

```bash
cmake -S native/ubsmem -B build/ubsmem
cmake --build build/ubsmem
```

灵衢 / openEuler 节点使用真实 SDK：

```bash
cmake -S native/ubsmem -B build/ubsmem \
  -DSCCS_WITH_UBSMEM=ON \
  -DUBSMEM_PREFIX=/usr/local/ubs_mem

cmake --build build/ubsmem
```

UBS 环境检查、单节点 smoke test、跨进程与跨节点验证的完整步骤，见源码仓库 `python_sdk/docs/guides/ubs-memory-quickstart.md` 与 `python_sdk/docs/test/ubs-memory-validation-manual.md`。

## TTL 说明

- `SccsConfig.ttl_seconds` 默认 86400 秒（1 天），经适配器链路透传到压缩写入的 `setex`。
- OpenClaw 插件侧对应配置项 `ttlSeconds`，默认同为 86400。
- 原文过期后 REF 无法恢复，模型会收到 missing 结果；应根据任务时长合理设置保留时间。
- 各后端过期行为不同：内存 / Redis 依赖其自身 TTL 机制；文件后端依赖 `sweep()` 或读取时清理；UBS object 主要依赖读取时过期清理与显式清理，无独立后台 sweeper。

## 收益口径说明

SCCS 收益与存储后端收益需要分开衡量：

- **SCCS 收益**看模型输入侧：压缩前后 prompt tokens、每轮累计卸载量、每个 REF 回读一次后的净节省、任务成功率是否下降。
- **后端收益**看存储侧：payload 是否真正写入目标后端、fallback_count 是否为 0、跨进程 / 跨节点能否恢复同一 REF、与磁盘对照相比的延迟与资源占用。

存储后端的替换不会额外减少模型 token，它优化的是卸载后 payload 的共享与访问路径。

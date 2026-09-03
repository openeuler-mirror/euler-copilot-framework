# 常见问题

## 安装与接入类

### Q：安装哪个组件？

按所用框架选择：Python 技术栈（OpenAI / LiteLLM / SWE-agent / mini-swe-agent / InfiAgent / LangChain / LangGraph）安装 Python SDK（`pip install sccs`）；使用 OpenClaw 框架则加载 `sccs-context` 插件。两者共用同一套 REF_ID 协议。

### Q：`fetch_original_data` 工具没有出现在模型工具列表中？

- Python SDK：确认已通过对应适配器安装 hook（如 `openai_install`）。
- OpenClaw：确认配置中 `tools.alsoAllow` 包含 `"fetch_original_data"`；工具送达是配置驱动的，缺少该条目则模型无法调用恢复。

### Q：为什么进程 A 压缩的内容，进程 B 恢复不了？

默认内存后端（memory）只在单进程内有效，进程退出即丢失。跨进程或跨节点共享必须使用 Redis 或 UBS Memory 后端。

### Q：OpenClaw 下压缩不生效（预检 SCCS NOT ACTIVE）？

常见原因与处理如表 1 所示。

- 表 1 OpenClaw 接入常见故障

| 症状 | 原因 | 处理 |
| ---- | ---- | ---- |
| 预检 SCCS NOT ACTIVE | 插件配置或 dist 有问题 | 确认 `plugins.load.paths` 指向插件目录、配置项无误；必要时在插件目录重新 `npm run build` |
| 用 PATH 上的 `openclaw` 命令验证无效 | PATH 上是旧版本 CLI | 必须 `node <openclaw-main 路径>/openclaw.mjs ...` |
| 写了 `openclaw agent --local exec ...` 压缩不生效 | `--local` 是父级 boolean flag，命令路径被解析为 `["agent","exec"]`，preload 静默丢失 | 正确形态是 `openclaw agent --local <prompt>`；`agent exec` 是另一条无 preload 的路径 |
| Windows 下 eval 全部报 error、grading 崩溃 | GBK 编码问题 | 相关文件读写显式 UTF-8；进容器的脚本必须 LF 行尾 |
| `EBUSY ... openclaw.sqlite` | Windows 临时 state 清理失败 | 统一使用独立的 `OPENCLAW_STATE_DIR` |

### Q：跨平台迁移插件后无法加载？

node_modules 含平台原生依赖，Windows 与 Linux 之间不可直接复制。迁移后删除 node_modules 与 dist，重新 `npm install && npm run build`。

## 使用与调优类

### Q：压缩后模型回答质量下降怎么办？

- 适当调高 `compress_threshold`，只压缩更大的输出。
- 调大 `summary_max_chars` / `summaryMaxChars`，给模型更长的摘要。
- 确认 `useSmartSummary` / `enable_smart_summary` 开启（结构化摘要优于普通截断）。
- SCCS 具备上下文感知能力，会保护最近的指令与错误相关上下文；仍不满足时以任务验收结果为准调整参数。

### Q：模型反复 fetch 又被压缩，死循环？

不会。`fetch_original_data` 的返回结果被标记为受保护内容，且已含 `[REF_ID: ...]` 的内容不会被再次压缩，循环保护是内建行为。

### Q：什么时候应该调低阈值？什么时候调高？

代码搜索 / 测试日志频繁、上下文增长快的任务可以调低（如 1000）以尽早卸载；对摘要敏感、小输出占比高的任务保持默认 3000 或更高。建议以输入 token 统计和任务成功率为准做 A/B 对比。

### Q：TTL 设置过短会有什么影响？

原文过期后 REF 无法恢复（返回 missing），模型只能依赖摘要工作。TTL 应覆盖任务的最长会话时长，默认 86400 秒（1 天）适合绝大多数单次任务。

### Q：摘要生成会额外消耗 LLM token 吗？

不会。摘要由确定性规则算法（结构化摘要提取）生成，零 LLM 成本。

### Q：REF_ID 可以当作安全凭据吗？

不可以。REF_ID 是内容 MD5 摘要（FIPS 模式下以 `usedforsecurity=False` 使用，非安全用途），用于内容寻址而非鉴权。生产环境请为存储 key 增加 tenant / thread namespace 并做访问控制。

## 验收类

### Q：如何科学地度量 SCCS 收益？

关注模型输入侧：压缩前后 prompt tokens、每轮累计卸载量、每个 REF 回读一次后的净节省、cached input 与 uncached input 的成本差异，以及任务成功率是否下降。SWE-bench 是推荐的验收路径（代码 Agent 会把搜索、文件读取、测试输出反复放入后续 prompt）；DA-Bench 更适合验证 InfiAgent 接入正确性与后端链路。验收手册见源码仓库 `python_sdk/docs/test/`。

### Q：能直接用 CSV 文件大小估算 SCCS 收益吗？

不能。只有实际进入后续模型 prompt 的观察内容才属于 SCCS 可卸载对象，文件大小与进入上下文的内容是两回事。

### Q：total token 数字能直接当计费量吗？

不能简单等同。缓存读（cache_read）通常按输入单价约 1/50 计费且占比很高，直接用总量对比会产生方向性误判，对比口径应以 uncached input 为准。

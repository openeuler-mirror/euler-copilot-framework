# OpenClaw Plugin User Guide

## Overview

`sccs-context` is the SCCS plugin for the OpenClaw agent framework (TypeScript port). It rewrites oversized tool results into `[REF_ID: ...]` summary placeholders and registers the `fetch_original_data` tool so the model can restore originals on demand, all without modifying any OpenClaw source code.

- **Compression point**: the `agentToolResultMiddleware` middleware rewrites tool results above the threshold into `[REF_ID: <md5>] (Summary: ...)`; the original is written into the storage backend (memory / fs / redis) under the key `ctx:<hash>` with a TTL.
- **Restore point**: the `fetch_original_data` tool resolves REF_IDs back to the stored originals, returning `{ items, missing_ref_ids }`.
- **Loop protection**: `fetch_original_data` is always in the protected tool set; its results and content already carrying a REF_ID are never re-compressed.

## Installation Requirements

> - OpenClaw 2026.8.1 or later (the plugin requires `pluginApi >= 2026.8.1`).
> - The plugin is loaded from source via `plugins.load.paths`; no pre-build is required.
> - `fetch_original_data` must be allowed via `tools.alsoAllow` before it is delivered to the model.

## Integration in Three Steps (Zero Patch)

Integration does not modify any OpenClaw source code: **1. write the configuration -> 2. run `agent --local` -> 3. verify**.

### Step 1: Write the configuration file

Register the plugin directory and enable the `sccs-context` entry in the OpenClaw configuration file:

```json
{
  "tools": {
    "profile": "coding",
    "alsoAllow": ["fetch_original_data"]
  },
  "plugins": {
    "load": {
      "paths": ["/opt/sccs/openclaw_plugin"]
    },
    "entries": {
      "sccs-context": {
        "enabled": true,
        "hooks": { "allowConversationAccess": true },
        "config": {
          "enabled": true,
          "threshold": 3000,
          "summaryMaxChars": 600,
          "storageBackend": "memory",
          "ttlSeconds": 86400,
          "useSmartSummary": true,
          "logLevel": "info"
        }
      }
    }
  }
}
```

> [!NOTE]Note:
>
> `tools.alsoAllow: ["fetch_original_data"]` is an exact-tool-name allow rule. It only permits the SCCS tool and does not bring in tools of other bundled plugins.

### Step 2: Run the agent

```bash
node <openclaw path>/openclaw.mjs agent --local \
  --session-key "agent:main:my-task" \
  --message-file <prompt.md> \
  --model <model-id> \
  --json
```

> [!NOTE]Caution:
>
> The compression middleware and global hooks depend on the plugin registry activation triggered by `--local`. The correct form is `openclaw agent --local <prompt>`; `agent exec` is another path without preloading, and mixing them causes compression to silently fail. The delivery of plugin tools (such as `fetch_original_data`) is configuration-driven and unrelated to `--local`.

### Step 3: Verify activation

Watch the runtime logs (stderr). The following key line indicates the compression pipeline is working:

```text
[plugins] [sccs] compressed exec result: 4901 -> 779 chars     <- compression triggered (INFO level, visible by default)
```

The restoration path can be verified with a probe: construct a question whose answer appears only at the very end of the full original. If the model answers correctly after calling `fetch_original_data`, restoration works.

## Configuration

- Table 1 sccs-context plugin configuration

| Option | Type | Default | Description |
| ------ | ---- | ------ | ---- |
| enabled | boolean | true | Master switch; when false, the middleware and restoration tool become no-ops |
| threshold | integer | 3000 | Compress a tool result when its text exceeds this many characters |
| summaryMaxChars | integer | 500 | Summary length cap (characters), range 10~2000 |
| storageBackend | string | memory | Storage backend: memory / fs / redis |
| storageDir | string | sccs-storage | Directory used by the fs backend; relative paths resolve against the plugin root |
| redisUrl | string | redis://localhost | Connection URL for the redis backend |
| ttlSeconds | integer | 86400 | Retention period of stored originals (seconds) |
| matcher | string[] | [] | Allowlist of tool names whose results are compressed; empty means all (fetch_original_data always excluded) |
| useSmartSummary | boolean | true | Enable the structured (non-LLM) summarizer; when false, summaries are plain truncations |
| logLevel | string | info | Minimum log level emitted by the plugin: debug / info / warning / error / none |

> [!NOTE]Note:
>
> `fetch_original_data` is never compressed regardless of the matcher configuration. The redis backend relies on the optional ioredis package; the code supports it but it has not been field-tested. Verified backends are memory and fs.

## Storage Backend Selection

- **memory**: in-process Map, the default, suitable for single-process tasks.
- **fs**: JSON files on disk, recoverable across process restarts, suitable for single-machine persistence; the directory is specified via `storageDir`.
- **redis**: cross-process sharing; the connection is specified via `redisUrl`.

For detailed constraints and selection advice on each backend, see the [Storage Backend User Guide](./storage_guide.md).

## Python Bridge Service (Optional)

The Python SDK ships a standalone HTTP bridge service (`sccs-openclaw`) that provides compress / fetch capabilities backed by Python-side storage backends for OpenClaw:

```bash
sccs-openclaw --host 127.0.0.1 --port 8123 \
  --summary-max-chars 300 --ttl-seconds 86400
```

- Table 2 Bridge service endpoints

| Endpoint | Method | Request body | Response |
| ---- | ---- | ------ | ---- |
| /health | GET | - | `{"status": "ok"}` |
| /compress | POST | `{"content": "...", "summary_max_chars": 300, "ttl_seconds": 86400}` | `{"ref_id": "...", "summary": "..."}` |
| /fetch | POST | `{"ref_ids": ["..."]}` | `{"items": [{"ref_id": "...", "content": "..."}]}` |

## Cross-Platform Deployment Notes

The integration mechanism (`agent --local` + configuration) is identical across platforms. Environment-level differences are shown in Table 3.

- Table 3 Windows vs Linux deployment differences

| Item | Windows | Linux |
| ------ | ------- | ----- |
| node_modules | Compiled and installed on Windows | Must be deleted and reinstalled with `npm install && npm run build`; native dependencies cannot be copied across platforms |
| OpenClaw config directory | `~/.openclaw-dev/` | `~/.openclaw/` |
| File encoding | Watch out for GBK / CRLF issues | System default UTF-8 / LF, no such issues |

## Plugin Development and Testing

```bash
cd openclaw_plugin
npm install
npm test           # vitest unit tests
npm run typecheck  # tsc --noEmit type check
npm run build      # build dist/
```

> [!NOTE]Note:
>
> With `OPENCLAW_DIST=<dist path of an openclaw-main checkout>` set, `npm test` additionally runs integration tests against the real OpenClaw middleware runner; without it, those are skipped and only the core test suite runs.

## Summary

Through "configuration + `agent --local`", SCCS can be integrated with zero patches. After integration, large tool outputs are read back only once when needed instead of residing in every subsequent prompt round, significantly reducing token and context overhead. For more tuning and troubleshooting information, see [FAQ](./faq.md).

# semantics

 [English](./README_EN.md) | 简体中文

该插件包样例为openEuler Intelligence本地数据文件夹内semantics/子文件夹的目录结构与示例。

结构定义如下：

```text
- semantics/
| - app/                   # 应用相关数据
| | - test_app/            # 样例应用
| | | - metadata.yaml      # 应用的元数据
| | | - icon.png           # 应用的图标
| | | - flow/              # 应用中的工作流信息
| | | | - test.yaml        # 样例工作流
| - call/                  # 自定义Python工具相关数据
| | - __init__.py
| | - test_call/           # 样例用户工具
| | | - __init__.py
| | | - user_tool.py       # Python工具代码
| - service/               # 语义接口&MCP相关数据（服务）
| | - test_service/        # 样例服务
| | | - metadata.yaml      # 服务的元数据
| | | - mcp-config.json    # MCP服务的配置
| | | - openapi/           # API相关信息
| | | | - api.yaml         # 样例API文件
| | | - mcp/               # MCP程序文件夹
```

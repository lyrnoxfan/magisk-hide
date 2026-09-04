# Root command API

所有响应均为 `{"success":true,"message":...,"data":...}` 或统一 `success:false/error` JSON。通过 `su -c /data/adb/modules/folderhide/action.sh …` 调用；参数是独立 argv，绝不可经 `sh -c` 拼接。

| 命令 | 参数 | 作用 |
|---|---|---|
| `status` / `list` | 无 | 状态 / 规则 JSON |
| `add` | `PATH [global|app_specific|temporary] [pkg1,pkg2] [epoch]` | 验证并创建、热应用 |
| `update` | `ID PATH MODE PACKAGES UNTIL` | 原子更新后仅重载该 ID |
| `delete ID` | | 卸载并删除 |
| `enable ID` / `disable ID` | | 切换并热更新 |
| `reload` | | 清理记录的挂载并全量协调 |
| `logs [N]` / `clear-logs` | | JSON 日志 / 清空 |
| `export` / `import FILE` | | 导出 JSON / 导入受控 db 文件 |
| `safe-on` / `safe-off` | | 安全模式开关 |

HTTP 路由（仅适用于认证的外部 bridge）为：`GET /api/status`、`GET/POST /api/rules`、`PUT/DELETE /api/rules/:id`、`POST /api/rules/:id/enable|disable`、`GET /api/logs`、`POST /api/module/reload`。bridge 必须使用结构化 argv 调用上表，不得将 JSON 直接解释为 shell。

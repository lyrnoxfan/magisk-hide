# FolderHide — Magisk 文件隐藏模块

> **安全优先的实际可安装实现。** FolderHide 从不删除、移动或 `chmod` 用户文件。它仅以空 tmpfs（目录）或空 bind mount（文件）临时遮蔽路径；卸载/安全模式会卸载记录的挂载。

## 技术评估与选型

| 方案 | 全局可见性 | 指定 App | 稳定性 / 结论 |
|---|---|---|---|
| A. bind/tmpfs 覆盖 | 取决于 mount propagation；当前 namespace 内有效 | 否 | **本项目的安全基线**；不改真实数据 |
| B. Magisk mount namespace | Magisk/Android 版本相关 | 否 | 无法保证传播至已经创建的所有 App namespace |
| C. 按 UID namespace | 否 | 理论可行 | Android 没有稳定公开 shell API；不能可靠实现 |
| D. Zygisk 注入 | 可在目标进程拦截文件访问 | 是 | 需要独立 native/Zygisk 伴侣、SELinux 与 ABI 维护；本纯 shell 模块不假装支持 |
| E. native daemon | 可做 namespace 操作 | 有条件 | 高风险、复杂且 Android/OEM 兼容性差 |

因此，`global` 使用 A；`app_specific` 被**保存但不挂载**，并记录警告，避免意外影响所有应用。真正的“ENOENT”需要目标进程内拦截（例如经过审计的 Zygisk native companion）；空目录/不可读空文件是 mount 层最接近、可恢复的替代行为。现代 Android 的每进程 mount namespace 意味着即使全局规则成功，也不能承诺覆盖启动前已隔离的进程。请先在非关键路径测试。

## 目录和生命周期

```text
FolderHide/
├── module.prop customize.sh post-fs-data.sh service.sh uninstall.sh action.sh system.prop
├── scripts/{core,mount,apps}.sh
├── config/{rules.json,settings.json}       # ZIP 内初始模板
├── webroot/{index.html,css/app.css,js/app.js}
├── docs/API.md
└── build.sh
运行时：/data/adb/folderhide/{config,logs,runtime,backup}/
```

* `post-fs-data.sh` 只创建运行目录和校验配置，绝不挂载：此时 CE 存储和 framework 尚未就绪。
* `service.sh` 以后台任务等待 15 秒后应用规则，单条失败不会阻塞启动或中止其余规则。
* `scripts/mount.sh` 记录每次成功挂载，重载时仅卸载/应用受影响规则；启动全量 reconcile 会先清理旧记录，避免重复挂载。
* `uninstall.sh` 先卸载已记录挂载。默认删除数据；安装前创建 `/data/adb/folderhide/keep-data` 可保留数据。

## 安装、使用与安全模式

1. 在电脑执行 `./build.sh`，将生成的 `Releases/FolderHide-v1.0.0.zip` 作为 GitHub Release 附件上传（不要提交 ZIP 到 PR），再用 Magisk 安装，然后重启。
2. 在 root shell 添加目录：`su -c '/data/adb/modules/folderhide/action.sh add /storage/emulated/0/Download/Test global'`。
3. 添加文件：同一命令会自动识别类型。查看：`action.sh list`；重载：`action.sh reload`。
4. 紧急恢复：`su -c 'touch /data/adb/folderhide/disable'` 后重启，或执行 `action.sh safe-on`。删除该文件并 `safe-off` 后恢复。

路径必须存在、必须绝对，且只允许字母、数字和 `._/@+:-`。模块拒绝 `/system`、`/vendor`、`/product`、`/apex`、`/data/adb`、`/proc`、`/sys`、`/dev`、`/mnt` 和任何包含 `..` 的路径。这样也消除了 shell 注入；所有变量均双引号引用，代码没有 `eval`。

## WebUI 与 API

`webroot` 是 Material You 风格、响应式静态界面，支持系统深浅色和规则增删开关的 API bridge。**Magisk 模块规范没有通用的、可由静态网页调用 root shell 的 HTTP/RPC API**；因此浏览器在没有 Root Manager 提供 `window.FolderHideApi.request()` bridge 时明确显示只读说明，不会伪造可管理功能。`action.sh` 是可运行、稳定的 root API；详见 [docs/API.md](docs/API.md)。任何管理器 bridge 必须把请求映射到该命令并做认证，不能把浏览器输入拼接成 shell。

## 兼容性、限制与排障

* 目标是 Android 10+、当前 Magisk。KernelSU/APatch 可能运行脚本，但 mount propagation 和 WebUI bridge 不保证一致；先测试。无需 Zygisk 的 global 基线不承诺跨 namespace；按应用隐藏需要 Zygisk companion。
* SELinux/OEM 内核可能拒绝 tmpfs 或 bind mount；检查 `action.sh logs` 和 `logcat`。挂载失败只跳过该规则。
* 文件规则显示为不可读的空文件、目录规则显示为空目录，并不保证 `stat()` 返回 ENOENT。
* 导出 `action.sh export > backup.json`；导入当前为受控 `rules.db` 格式：先备份，使用 `action.sh import /absolute/path`。损坏配置应先用备份恢复；每次写入通过临时文件+`mv` 原子替换且使用目录锁。
* 卸载前可执行 `action.sh safe-on`。若系统无法启动，在 recovery 删除 `/data/adb/modules/folderhide` 或创建 `/data/adb/folderhide/disable`。

## 发布维护者说明

`Releases/` 仅是本地构建输出目录，ZIP 由 `.gitignore` 排除，避免 PR 系统拒绝二进制 diff。发布时运行 `./build.sh`，然后将生成的 ZIP **作为 GitHub Release asset 上传**；不要将其 `git add`。

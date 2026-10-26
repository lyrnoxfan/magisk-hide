# FolderHide

一个 KernelSU / Magisk 文件内容遮罩模块。它通过只读空目录（tmpfs）或空文件（bind mount）覆盖指定路径，不删除原始内容；恢复时卸载自己拥有的挂载。

## 先明确作用范围

- 目录仍然存在，但内容为空；文件仍存在，读取为空。它不是让路径名消失的工具。
- 不隐藏 root、解锁状态或模块本身，不提供 Play Integrity、银行应用、游戏反作弊等检测绕过保证。
- 系统命名空间与应用命名空间不同。模块先进入 PID 1 的挂载命名空间，服务每 5 秒检查本地挂载与到期状态，每 6 次本地检查才扫描一次 Android 应用 UID / Zygote 的独立挂载命名空间（约 30 秒加处理耗时），逐个尝试挂载、验证、到期恢复和失败重试。配置操作仍立即触发扫描；临时到期在下一个本地检查立即触发跨命名空间恢复，失败每轮重试。无规则、无挂载且无继承来源记录时不扫描进程。`/data/media/<user>/...` 在应用侧映射为 `/storage/emulated/<user>/...`，仅在该实际路径存在时尝试。
- 这是轮询式覆盖，不是 Zygisk 的进程创建前钩子。新进程在首次扫描前、已打开的文件描述符、缓存、其他存储别名以及不可进入的命名空间可能仍看到原内容。不能用它保护秘密免受恶意应用读取。
- `mounted_rules` 只统计系统命名空间里核对过内核 mount ID 的规则。`namespace_report` 单独显示上次观察到的应用命名空间核对结果（verified / failed / pending），不代表所有应用均不可见。没有进程时 observed 为 0，不是隐藏成功证明。
- KSU 后端仍明确拒绝 `app_specific` 挂载模式，避免假报成功。分应用视图由新增的独立 [LSPosed companion APK](companion/README.md) 实现，必须启用目标作用域并关闭重叠的全局规则；它与挂载式内容遮罩不同，框架注入效果尚待验收。

## 安装

要求 Android 10+、root，以及管理器提供的 BusyBox（含 `flock`、`nsenter`、`readlink`、`awk`、`stat`）。脚本优先使用 KernelSU 的 `/data/adb/ksu/bin/busybox` 或 Magisk 的 `/data/adb/magisk/busybox`；不会下载二进制、关闭 SELinux、停止应用或修改其他模块。

运行 `python3 tools/package.py`，产物为 `dist/FolderHide-1.2.0.zip`。ZIP 根目录直接包含 `module.prop`，不是外套 `FolderHide/` 的源码压缩包。在管理器中选择此 ZIP 安装并重启。

KernelSU：从模块管理器打开 WebUI。桥接代码随模块本地提供，没有裸 npm 导入、CDN 或编译依赖。Magisk 本身不提供 KernelSU WebUI 桥接，可使用 root 命令行；第三方 WebUI 插件未验证。

首次试用请选择无关紧要的测试目录。当前仅接受存在的用户存储子路径（`/storage/emulated/<user>/...`、`/data/media/<user>/...`）及 `/data/local/tmp/...`。拒绝系统目录、存储根目录、重叠规则、控制字符和危险符号链接。不要把模块当成备份或访问控制边界。

用户报告的 Android 17 / 最新版 KernelSU 尚无实际设备测试；主机测试不能代替该环境验证。

## 命令行

在 root shell 中执行：

```sh
MOD=/data/adb/modules/folderhide
sh "$MOD/action.sh" status
sh "$MOD/action.sh" add /storage/emulated/0/Download/test global
sh "$MOD/action.sh" list
sh "$MOD/action.sh" disable 1
sh "$MOD/action.sh" enable 1
sh "$MOD/action.sh" delete 1
sh "$MOD/action.sh" reload
sh "$MOD/action.sh" logs 200
```

临时规则：`add PATH temporary '' UNIX_EXPIRY`，到期后由服务卸载，而非只在启动时检查。服务可重试加密存储解锁后才出现的路径和临时挂载失败；健康挂载不反复重挂。

失败会返回非零退出码和 JSON 错误。`APPLY_FAILED` 中 `data.saved=true` 表示配置已保存但至少一处应用失败，不要重复添加；查看日志并刷新 / `reload`。命名空间路径尚未出现会在 `pending` 中显示并等待后续扫描。

## 安全模式与恢复

```sh
sh "$MOD/action.sh" safe-on   # 持久停止应用规则，恢复可进入命名空间中的本模块挂载
sh "$MOD/action.sh" safe-off  # 关闭安全模式并重新应用
```

卸载失败会保留挂载账本，不会声称成功或抹掉恢复线索。服务在安全模式中继续重试卸载；卸载模块时会先开启安全模式并尝试停止自己的服务，配置保留供重装。若不能进入某个仍存活的命名空间，挂载可能保留到进程退出或重启；保持安全模式重启不会重新应用规则。不会强制停止应用、删除原文件或卸载外部模块的挂载。

`/data/adb/folderhide/config/rules.db` 是实际持久化数据库。旧版本正常生成的 `rules.db` 可保留；旧版 app_specific 行会保留但明确失败，不冒充支持。原 `config/rules.json`、`settings.json` 只是未连接的示例文件，不控制运行时。

导出和导入使用同一种带版本头的 `.db` 文本：

```sh
sh "$MOD/action.sh" export > /storage/emulated/0/Download/folderhide.db
sh "$MOD/action.sh" import /storage/emulated/0/Download/folderhide.db
```

导入会先完整校验并备份旧库，再替换全部规则；失败不覆盖旧库。WebUI 提供文本导出、日志、安全模式和设备路径导入。数据库、挂载账本和日志保留在 root 私有目录。

## 验证与开发

```sh
python3 tests/test_runtime.py            # 控制面沙箱：Android/mount 命令被模拟
node tests/bridge.mjs                   # JS 桥接、错误与 shell 引号测试
bash tests/real_mounts.sh               # Linux 真挂载；需 sudo + mount namespace 权限
uv run --with playwright python tests/test_webui.py  # Chromium + 模拟 KSU 桥接
python3 tools/package.py
```

真实 Linux 测试在私有挂载命名空间中运行，不触碰主机全局挂载。它验证文件 / 目录遮罩、恢复、不反复重挂，以及既有和新派生命名空间的覆盖与恢复；这些仍不是 Android / FUSE / SELinux / 实际应用可见性的证明。

具体修复依据、测试计数及限制见 `docs/repair-validation.md`。

## LSPosed 分应用 companion

同仓 `companion/` 包含可构建 APK、按包名路径规则、只读 UID 绑定 provider、Java 文件视图 hook 及 best-effort libc native hook，并有 selected/control 多进程验收夹具。KSU WebUI 可生成显式包名 JSON，但不自动停用挂载、不自动安装 APK。详见 companion 使用说明和支持矩阵。不要把已编译、主机测试、Android provider 测试当成 LSPosed/Android 17 效果证明。

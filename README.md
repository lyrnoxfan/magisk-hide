<div align="center">

# FolderHide（隐藏文件夹模块）

**基于挂载的只读空内容遮罩 —— 让指定目录变空、文件读空，而不删除原始内容。**

![Platform](https://img.shields.io/badge/platform-Android%2010%2B-3DDC84?logo=android&logoColor=white)
![Root](https://img.shields.io/badge/root-Magisk%20%7C%20KernelSU-orange)
![Shell](https://img.shields.io/badge/Shell-BusyBox-4EAA25?logo=gnu-bash&logoColor=white)
![Java](https://img.shields.io/badge/Java-17-007396?logo=openjdk&logoColor=white)
![C++](https://img.shields.io/badge/C%2B%2B-17-00599C?logo=cplusplus&logoColor=white)
![Python](https://img.shields.io/badge/Python-3-3776AB?logo=python&logoColor=white)

</div>

## 简介

FolderHide 是一个 KernelSU / Magisk 模块，通过只读空目录（tmpfs）或空文件（bind mount）覆盖指定路径，实现对文件内容的遮罩。原始内容不会被删除，恢复时只需卸载模块自己拥有的挂载。它面向「目录仍在但内容为空、文件仍在但读取为空」的需求，配套一个 KernelSU WebUI 管理界面，以及同仓可独立构建的 LSPosed companion APK 提供分应用视图。

## ✨ 功能特性

- **内容遮罩而非删改**：用 tmpfs / bind mount 覆盖目标路径，不触碰原文件，恢复即卸载自有挂载。
- **全局规则管理**：支持添加、更新、启用、禁用、删除、重载规则，并查看状态与日志。
- **临时规则**：`temporary` 规则带 UNIX 到期时间，到期后由后台服务卸载，而非仅在启动时检查。
- **跨命名空间处理**：服务进入 PID 1 挂载命名空间，并按周期扫描应用 UID / Zygote 的独立挂载命名空间，逐个尝试挂载、验证、到期恢复与失败重试。
- **安全模式**：`safe-on` 持久停止应用规则并尽力恢复本模块挂载，`safe-off` 关闭并重新应用。
- **导入 / 导出**：基于带版本头的 `.db` 文本，导入先完整校验并备份旧库，失败不覆盖。
- **WebUI 管理**：KernelSU 模块管理器内打开，支持规则视图、日志、安全模式、设备路径导入与文本导出；桥接代码随模块本地提供，无 CDN 或编译依赖。
- **LSPosed 分应用 companion**：独立 APK，按包名提供文件路径「看不到」视图（Java hook + best-effort libc native hook + 只读 UID 绑定 provider）。

## 🧱 技术栈 / 架构

| 部分 | 技术 |
|---|---|
| 模块主体 | Android Shell 脚本（BusyBox `ash`），`module.prop` + `customize.sh` + `service.sh` + `action.sh` |
| 挂载与命名空间 | tmpfs / bind mount、`nsenter`、`flock`、`readlink`、`awk`、`stat` |
| WebUI | 原生 HTML / CSS / JavaScript（`webroot/`），本地 `bridge.js` 桥接 KSU |
| LSPosed companion | Java + C++（NDK），Gradle + CMake，Xposed API 82 |
| 工具与测试 | Python 3、Node.js、Bash |

## 🚀 快速开始 / 构建

**环境要求**：Android 10+、root、管理器提供的 BusyBox（含 `flock`、`nsenter`、`readlink`、`awk`、`stat`）。脚本优先使用 `/data/adb/ksu/bin/busybox` 或 `/data/adb/magisk/busybox`，不会下载二进制、关闭 SELinux、停止应用或改动其他模块。

```sh
# 1) 生成可安装模块 ZIP（产物：dist/FolderHide-1.2.1.zip）
python3 tools/package.py

# 2) 在 KernelSU / Magisk 管理器中选择该 ZIP 安装并重启
```

> ZIP 根目录直接包含 `module.prop`，不是外套 `FolderHide/` 的源码压缩包；GitHub 的源码 ZIP 不能直接当模块安装。

**命令行（root shell）**：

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

**LSPosed companion 构建**（JDK 17、Android SDK 35、NDK 27.2.12479018、CMake 3.22.1、Gradle 8.9 wrapper）：

```sh
cd companion
./gradlew :app:assembleDebug :app:assembleRelease :app:testDebugUnitTest :app:lintRelease
```

**测试**：

```sh
python3 tests/test_runtime.py            # 控制面沙箱：Android/mount 命令被模拟
node tests/bridge.mjs                   # JS 桥接、错误与 shell 引号测试
bash tests/real_mounts.sh               # Linux 真挂载；需 sudo + mount namespace 权限
uv run --with playwright python tests/test_webui.py  # Chromium + 模拟 KSU 桥接
```

## 📂 目录结构

```text
.
├── FolderHide/          # 模块源码：action.sh / service.sh / scripts/ / webroot/
├── companion/           # LSPosed 分应用 APK（Java + C++，Gradle 工程）
├── tools/package.py     # 生成可安装模块 ZIP
├── tests/               # 控制面、桥接、真挂载、WebUI、native 等测试
├── docs/                # 修复依据与验证限制文档
├── .github/workflows/   # CI：校验、companion 构建、Release
├── README.md
└── README.txt
```

## ⚠️ 作用范围与边界

- 目录仍然存在但内容为空，文件仍然存在但读取为空；**不隐藏路径名本身**，也不隐藏 root、解锁状态或模块自身，不提供 Play Integrity、银行应用、游戏反作弊等检测绕过保证。
- 这是**轮询式覆盖**，不是 Zygisk 的进程创建前钩子。新进程在首次扫描前、已打开的文件描述符、缓存、其他存储别名以及不可进入的命名空间可能仍看到原内容；不能用来保护秘密免受恶意应用读取。
- `mounted_rules` 只统计系统命名空间中核对过 mount ID 的规则；`namespace_report` 是应用命名空间的观察结果（verified / failed / pending），不代表所有应用均不可见，observed 为 0 并非隐藏成功证明。
- KSU 后端明确拒绝 `app_specific` 挂载模式以避免假报成功；分应用视图由独立 LSPosed companion APK 实现，须启用目标作用域并关闭重叠的全局规则，框架注入效果尚待验收。
- 当前仅接受存在的用户存储子路径（`/storage/emulated/<user>/...`、`/data/media/<user>/...`）及 `/data/local/tmp/...`，拒绝系统目录、存储根、重叠规则、控制字符和危险符号链接。**不要把它当成备份或访问控制边界。**
- Android 17 / 最新版 KernelSU 尚无实际设备测试，主机测试不能代替该环境验证。

## 📄 许可 / 致谢

本仓库目前未包含 `LICENSE` 文件，未声明具体开源许可证，使用与分发前请自行确认授权。项目由 **FolderHide contributors** 维护（见 `module.prop` 的 `author` 字段）。

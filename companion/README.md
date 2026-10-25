# FolderHide LSPosed companion 1.2.0

同仓的独立 Android APK，为选中应用提供普通文件路径的“看不到”视图。它不是 KSU 全局挂载的替代实现，也不隐藏 root、模块、设备完整性或反作弊检测。

状态：实现和构建可用；未经 LSPosed 框架实际注入验收，不能视为 Android 17 兼容证明。请先用无重要数据的夹具验证。目标机有其他正常模块，不证明本模块正常。

## 使用

1. 安装已签名 APK。CI 的 `app-debug.apk` 为调试签名测试包；`app-release-unsigned.apk` 未签名，不能直接安装。使用不同证书更新需卸载旧 APK，先导出配置。没有发布正式 Release，也未提供受托管的生产签名。
2. LSPosed 中启用 FolderHide，只勾选目标应用，不勾系统框架；不需要勾本模块自己。要求兼容旧版 Xposed API 82 及 LSPosed Native Hook API 的实现。无法从“最新版”推断具体分支兼容性。
3. 在 FolderHide APK 配置规则，可粘贴 JSON，或从 KSU WebUI“设置与恢复”输入目标包名，点击“生成分应用 JSON”后将结果保存为 JSON 文件导入。导入只预览，不自动保存。
4. 保存后检查授权错误提示，彻底停止并重启目标应用所有进程。配置读取失败、不在作用域、无规则时保持原视图，不假称成功。Android 启动后重新应用规则读取授权；若目标后来才安装，重新打开 FolderHide 建立授权。
5. 先停用 KSU 中同一路径的全局/临时规则并核对恢复。全局内容遮罩会影响未选中应用，不能拿它伪装分应用有效。KSU 安全模式只管理 KSU 挂载，不清除 APK 规则。
6. 取消隐藏：删除对应 JSON 项并保存，再重启全部目标进程；或者在 LSPosed 取消对应作用域并重启应用。APK 不删除、不重命名真实文件，不关闭 SELinux。

```json
{
  "version": 1,
  "rules": [
    {
      "package": "io.github.lyrnoxfan.fhfixture",
      "path": "/storage/emulated/0/Download/folderhide-fixture/secret",
      "directory": true
    }
  ]
}
```

按包名分配，同包普通多进程各加载一次快照；不热更新。directory=true 隐藏路径及后代，false 只隐藏该路径。最多 256 条；允许 `/storage/emulated/<user>/<folder>/<child>` 以下普通路径、`/data/local/tmp/<child>` 测试路径。`/sdcard` 和 `/storage/self/primary` 只按主用户 0 映射，工作资料/次用户应写明确路径并在同一用户安装配置 APK。拒绝系统目录、存储根、路径控制字符和越出支持范围的可解析符号链接。不可访问的路径无法可靠解析别名；路径后续被换成符号链接也不是安全边界。

## 规则共享与权限

配置只保存在 APK 的私有 SharedPreferences，无世界可读文件、无 root shell 共享。导出的 JSON 包含包名/路径，需自行保护。规则 provider 只有 `call("snapshot", package)` 只读接口，Binder UID 必须与包名一致、同 Android 用户且不是 shared UID；其他包名查询、insert/update/delete/query 均拒绝。调用者只能获取自己包的规则，不能借包名枚举其他规则。

为解决 Android 11+ 目标应用没有 `<queries>` 的问题，管理 APK 对已配置目标显式授予 provider URI 只读权限，也建立包可见性；规则移除后撤回授予。provider 仍二次验证 UID。`QUERY_ALL_PACKAGES` 仅用于管理侧校验包名/共享 UID，无网络权限，不收集/上传应用列表。isolated UID、shared UID、跨用户调用不支持，不退回世界可读方案。

保存确认只表示配置写入，不能证明目标注入、原生 hook 或隐藏生效。日志显示配置加载、Java/native 安装数量和首次拦截；数量也不是效果证明。持久化失败可能已更新进程内偏好缓存，应重开 APK 核对，而非假称旧配置完全未变。

## 支持矩阵与边界

| 路径 | 实现 | 验证边界 |
|---|---|---|
| Java `File.exists/isFile/isDirectory`、元信息 | Xposed Java hook；隐藏返回 false/0 | 已编译，纯路径策略有 JVM 测试；尚无框架注入测试 |
| `File.list/listFiles`、读取构造器、常见 NIO 元信息/读取/枚举 | 过滤结果，隐藏路径返回不存在/异常；过滤器不收到被隐藏项 | 同上，不保证每种 ROM 的 libcore 调用/内联路径 |
| Android libcore Linux/BlockGuardOs | best-effort open/access/stat/lstat/readlink 等 | 方法缺失记录降级，不以 Java-only 冒充 native |
| native libc open/open64/openat/openat64/__open_2/__openat_2/fopen/access/faccessat/stat/lstat/fstatat/opendir/readdir/readdir64 | LSPosed Native Hook API 安装；返回 ENOENT，过滤 dirent；处理 fd 相对路径和可解析符号链接 | 相同 wrapper 的 Linux 实文件 interposition 测试通过；这不是 Android bionic/LSPosed 注入测试。ABI 只含 arm64-v8a/x86_64 |
| 原始/内联系统调用、自定义 syscalls、未覆盖 libc/其他 fortify 符号、直接 getdents/mmap/fstat | 不支持 | 夹具故意显示直接 syscall 仍能读到，绝不伪造不可见 |
| 预先打开 FD、内存缓存、其他进程/ContentProvider/MediaStore 代读 | 不支持 | 已打开 FD 的绕过在主机测试保留并验证 |
| 启动早期、Application 静态初始化/构造器、Application.attach 前代码 | 不支持 | hook 在 Application.attach 前回调中加载规则；不是进程创建前原子遮蔽 |
| 系统/isolated/shared UID、多用户交叉 | 不支持 | 拒绝而不共享全库配置 |

这是合作式进程内隐私视图，不是抵御恶意应用的访问控制。应用可以观察 hook、直接调用内核、保持缓存或委托其他进程。Java 侧拦截常见写操作防止误伤，但 native 未覆盖所有写/删除操作；不能拿它保护重要文件免遭应用修改。底层权限拒绝不能伪装为“隐藏有效”。

## 构建与测试

JDK 17，Android SDK 35、NDK 27.2.12479018、CMake 3.22.1；Gradle 8.9 wrapper 固定发行包 SHA-256。

```sh
cd companion
./gradlew :app:assembleDebug :app:assembleRelease :app:testDebugUnitTest :app:lintRelease \
  :app:assembleDebugAndroidTest :fixture:assembleDebug :fixture:assembleSelectedDebugAndroidTest :fixture:assembleControlDebugAndroidTest
cd ..
bash tests/native_view.sh
# 已启动 Android API30+ 模拟器、adb 在 PATH 时：
bash tests/android_provider.sh
```

`tests/android_provider.sh` 真实安装不同 UID 的 APK，测试私有存储、规则原子校验、包隔离、URI 授权及 provider 拒绝伪造/写入；它不安装 LSPosed，不是 hook 验收。CI 产物分别命名，避免把 provider 测试当隐藏证明。

## 框架实机/模拟器验收（尚待执行）

详见 [docs/acceptance.md](docs/acceptance.md)。必须同时满足选中隐藏、未选中正常、取消恢复；不能只看 UI 或日志。`fixture` 编译出 selected/control 两个可并存包，每个都有主进程和 `:remote`。不要对真实重要文件做初测。

参考 API：LSPosed 官方 [Native Hook](https://github.com/LSPosed/LSPosed/wiki/Native-Hook)、[Module Scope](https://github.com/LSPosed/LSPosed/wiki/Module-Scope)。使用旧版 API 为兼容维护中的 LSPosed 分支；具体框架版本与 Android 17 真机结果未知。

# 框架注入验收矩阵（不是已执行报告）

只在自有空白模拟器/测试机上执行；不要求用户重装原来的坏模块，不操作用户设备。下列步骤尚未在 LSPosed 中执行。

1. 用测试 APK（selected/control）和 companion APK，在兼容 LSPosed 环境安装。
2. `mkdir -p /sdcard/Download/folderhide-fixture/secret /sdcard/Download/folderhide-fixture/secret-sibling`，两个目录各放一份无重要数据的 data.txt；内容分别 private/public。保留独立原文件摘要。
3. 对两个 fixture 包开启“所有文件访问”测试权限，或者在模拟器 adb appops 显式授予 MANAGE_EXTERNAL_STORAGE。这是夹具权限，不是 companion 必需权限。两包未启用规则时先都能读到，排除底层权限假阳性。
4. LSPosed 模块作用域只勾 selected 包；companion 中仅配置 selected+secret。关闭同路径 KSU global/temporary 规则，确认控制应用不受全局影响。主机不得关闭 SELinux。
5. 彻底停止并重启两包，打开两包主界面和“独立进程重复探测”。selected 的 Java exists/NIO exists=false，父目录不枚举 secret，Java read 异常；control 两进程正常；secret-sibling 不受影响。
6. 核对 native stat/open 的同样差异，以及模块日志非零 native hook 和实际命中。native 不可用或差异未出现就记录失败，不能仅凭 Java 返回宣布 native 通过。直接 syscall 仍可读是已知边界，界面保留它。
7. 删除 companion 规则、保存、重启全部进程，两包四进程均恢复；原文件摘要与内容必须不变。再分别验证 file-only、symlink/别名、路径前缀边界。
8. 分别测试无作用域、未启用框架、无规则、缺少 provider 访问、shared/isolated UID、配置损坏/校验失败，记录无效原因而不是成功。JSON 校验失败应保存前拒绝；存储 I/O 失败须重新核对持久化状态。

记录 Android/ROM/ABI、KernelSU 和 LSPosed 具体分支/版本、PID、作用域、规则摘要、输出、日志及原文件摘要。Android 11 普通 provider 测试与 Linux LD_PRELOAD 测试不能填入“LSPosed 注入”或“Android 17 真机”栏。

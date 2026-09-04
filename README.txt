FolderHide 可刷入 Magisk 模块

此目录就是完整模块根目录，已包含模块信息（module.prop）、安装/启动/卸载脚本、规则配置和 WebUI。KernelSU 管理器会从 `webroot/` 加载原生 WebUI；该 WebUI 通过 KernelSU 的 JavaScript `exec` API 调用 `action.sh`，无需额外 Root Manager API Bridge，也不会执行 `su -c`。

打包：打开本目录，选中全部内容后压缩为 ZIP。压缩包第一层必须直接看到 module.prop、customize.sh、post-fs-data.sh、service.sh、action.sh、uninstall.sh、scripts/、config/、webroot/ 和 system.prop；不要再套一层文件夹。将该 ZIP 在 KernelSU 或 Magisk 的“从本地安装”中选择并安装，然后重启。KernelSU 中可直接打开模块 WebUI；其他管理器请在 root shell 中调用 `action.sh`。

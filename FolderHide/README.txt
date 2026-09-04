FolderHide 可刷入模块

KernelSU WebUI：本模块的管理界面位于 `webroot/`。在 KernelSU 管理器中打开模块 WebUI 即可使用；界面原生使用 `import { exec } from 'kernelsu'` 调用 `action.sh`，不需要额外的 “Root Manager API Bridge”，也不会在浏览器中执行 `su -c`。

打包方法：进入本文件夹，选中其中的全部文件和文件夹，压缩为 ZIP；ZIP 根目录必须直接包含 module.prop、customize.sh、service.sh、scripts/、config/ 与 webroot/，不要把最外层 FolderHide 文件夹一起压进 ZIP。随后在 KernelSU 或 Magisk 中选择该 ZIP 安装并重启。KernelSU 管理器提供交互式 WebUI；在其他管理器中可从 root shell 调用 `action.sh` 管理规则。

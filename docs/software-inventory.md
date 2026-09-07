# 软件清单与验收边界

本表对照用户更新后的清单。默认镜像目标为 Ubuntu 24.04、Linux amd64、
root 桌面。n8n、Dify 已从本轮范围移除；Unity Hub 与 Editor 默认安装。

本表已更新至源码 `7cb72c9` 的 r5 成品原生 amd64 验收，镜像身份和原始结果摘要见
[发布记录](release-validation.md)。安装清单检查已通过，`dpkg --audit` 无异常；
“已确认命令入口”仅表示成品中能找到该命令，不表示其完整工作流已运行。
本次核心 CLI 版本查询覆盖 Chrome、Firefox、Edge，均退出 0；其他功能只按下表
实际通过的项目记录，不能扩大为所有软件 GUI 均已验收。

| 类别 | 软件／工具 | 默认安装方式 | 命令或容器内 URL | 当前验收边界 |
| --- | --- | --- | --- | --- |
| CLI | Git | Ubuntu APT | `git` | 已确认命令入口；待仓库操作验收 |
| CLI | 7-Zip | Ubuntu `7zip` | `7z` | 已确认命令入口；待压缩／解压任务验收 |
| CLI | zip、unzip | Ubuntu APT；去除重复 zip | `zip`、`unzip` | 已确认命令入口；待压缩／解压任务验收 |
| CLI | aria2 | Ubuntu `aria2` | `aria2c` | 已确认命令入口；待下载任务验收 |
| CLI | nano | Ubuntu APT | `nano` | 已确认命令入口；待终端编辑验收 |
| CLI | Python | Ubuntu Python 3.12、pip、venv | `python`、`python3`、`python3 -m venv .venv` | 已确认 `python3` 入口并执行验收脚本；系统 Python 保留，项目依赖使用项目虚拟环境 |
| CLI | Rust | 官方 rustup 1.29.1，Rust 1.98.1 | `rustc`、`cargo`、`rustup` | 构建检查版本；成品已确认 `rustc`／`cargo` 入口；待编译任务验收 |
| CLI | Node.js／npm | 官方 Node.js 24.20.0 归档 | `node`、`npm` | 构建验证校验和及版本；成品已确认入口，npm 实际读取的源与配置一致 |
| CLI | FFmpeg | Ubuntu APT | `ffmpeg` | 已确认命令入口；待音视频任务验收 |
| 网页开发 | Vue | 固定依赖的 Vue 3.5.42＋Vite 示例项目 | `free-desktop-web open vue`；`http://127.0.0.1:5173` | 成品构建通过，锁文件和依赖目录存在；独立组件本地 HTTP 验证通过，未在成品重复浏览器交互验收 |
| 网页开发 | React | 固定依赖的 React 19.2.8＋Vite 示例项目 | `free-desktop-web open react`；`http://127.0.0.1:5174` | 成品构建通过，锁文件和依赖目录存在；独立组件本地 HTTP 验证通过，未在成品重复浏览器交互验收 |
| 浏览器 | Chrome | 官方固定 DEB、官方签名 APT 源 | `google-chrome` | `--version` 返回 152.0.7977.82；root 生产入口以 headless 模式读取本地 HTML，DOM 标记匹配且退出 0；未验收真实浏览器窗口 |
| 浏览器 | Firefox | Mozilla 官方固定 DEB | `firefox` | `--version` 返回 155.0 并退出 0；未验收真实浏览器窗口 |
| 浏览器 | Edge | 官方固定 DEB、官方签名 APT 源 | `microsoft-edge` | `--version` 返回 152.0.4191.66 并退出 0；root 启动包装已安装，未验收真实浏览器窗口 |
| 文档处理 | LibreOffice | Ubuntu APT | `libreoffice` | 文本→ODT→文本往返正文一致，Writer GUI 窗口及截图已确认；未覆盖所有文档功能 |
| 文档处理 | WPS | 官方 Linux 12.1.2.28080 DEB | `wps`、`et`、`wpp` | 已确认三个命令入口；待文档编辑／保存验收 |
| 文档处理 | TeX Live | Ubuntu APT：LaTeX、XeTeX、中文及常用扩展集合 | `pdflatex`、`xelatex`、`latexmk` | 已确认 `pdflatex` 入口；安装常用集合，未安装 `texlive-full`；待编译任务验收 |
| PDF | Stirling PDF | 固定官方 2.14.3 JAR、独立 JRE 与 Python venv | `free-desktop-web open stirling`；`http://127.0.0.1:8080` | 成品构建的构件／嵌入 UI／依赖检查通过；独立组件 PDF 合并及 DOCX→PDF 通过，未在成品重复端点验收 |
| 数据库建模 | drawDB | 固定 upstream commit，本地构建并保留对应源码 | `free-desktop-web open drawdb`；`http://127.0.0.1:3000/editor` | 成品构建通过；独立组件本地 HTTP 及先前 macOS 浏览器交互验证通过，未在成品重复交互验收；不代表已安装数据库服务器 |
| 数据分析 | Spyder | Ubuntu APT 与系统科学 Python 包 | `spyder` | 编辑器文本一致，Qt 事件循环工作，IPython 内核回复 `ok` 并返回 `FREE_DESKTOP_KERNEL_42`；截图已确认，4.969 秒通过 |
| 3D 建模 | Blender | Ubuntu APT | `blender` | 已确认命令入口；待 3D 操作验收 |
| 图像编辑 | GIMP＋PhotoGIMP | 官方 GIMP 3.2.4 AppImage 解包，应用 PhotoGIMP 3.1 配置 | `gimp`、`photogimp` | 已确认两个入口及 root 的 GIMP 配置文件；PhotoGIMP 是配置补丁；待图像编辑验收 |
| 流程图／SVG 导出 | draw.io | 官方 31.4.4 DEB | `drawio` | 已确认 root 包装命令入口；待绘图／导出验收 |
| 矢量绘图 | Inkscape | Ubuntu APT | `inkscape` | 已确认命令入口；待 SVG 编辑验收 |
| CAD | FreeCAD | 官方 1.1.3 AppImage 解包 | `freecad` | 官方构件摘要校验及安装完成，已确认入口；待建模验收 |
| 软件开发 | Visual Studio Code | 官方固定 DEB、签名 APT 源 | `code` | 已确认 root 包装命令入口；待编辑／终端功能验收 |
| 游戏开发 | Unity Hub | 官方 3.21.1 DEB | `unityhub` | 已确认入口及安装记录版本；待容器 GUI／账号流程验收 |
| 游戏开发 | Unity Editor | 官方公开 6000.3.23f1 Linux 归档 | `unity-editor` | 已确认入口、Editor 文件和固定版本／摘要验证记录；未预置已激活授权及额外平台模块；未验收 Editor GUI 或项目运行 |
| 游戏开发 | Godot | 官方 4.7.2 stable ZIP | `godot` | 已确认命令入口；待项目创建／运行验收 |
| 音频处理 | Audacity | Ubuntu APT | `audacity` | 已确认命令入口；待编辑／播放／导出验收 |
| 视频处理 | Shotcut | Ubuntu APT | `shotcut` | 已确认命令入口；待剪辑／导出验收 |
| 电路设计 | KiCad | Ubuntu APT，包含符号／封装等库 | `kicad` | 已确认命令入口；待原理图／PCB 工作流验收 |
| 电路设计 | LibrePCB | 官方 2.1.1 portable tar.gz | `librepcb`、`librepcb-cli` | 官方 SHA256 匹配并完成安装，已确认 `librepcb` 入口；待 GUI 工作流验收 |
| 地理与环境 | QGIS | Ubuntu APT，包含 GRASS 插件 | `qgis` | 已确认命令入口；待数据载入／空间分析验收 |
| 地理与环境 | GRASS GIS | Ubuntu APT | `grass` | 已确认命令入口；待 GIS 任务验收 |
| 医学图像 | 3D Slicer | 官方 5.12.3 Linux 归档 | `slicer`、`Slicer` | 官方 SHA512 匹配并完成安装，已确认 `Slicer` 入口；待 3D 图像及 Qt WebEngine 验收 |
| 科学图像 | Fiji | 官方 stable-20260307-1417 ZIP，自带 Java 8 | `fiji`、`ImageJ-linux64` | 官方 SHA256 匹配并完成安装，已确认 `fiji` 入口；待图像操作验收 |
| 文献管理 | Zotero | 官方 10.0.1 Linux tar.xz | `zotero` | 构件摘要校验及安装完成，已确认入口；待文献导入／保存验收 |

## 支撑组件

镜像还安装 XFCE、Xvfb、D-Bus、PulseAudio、x11vnc、noVNC、中文字体、
Mesa 软件渲染及桌面验收工具。PDF 服务需要的 OCR／转换依赖包括 Tesseract、
Ghostscript、qpdf、Poppler、Calibre、ImageMagick 等；这些是功能依赖，
不作为用户目录新增的推荐软件。

root Chromium／Electron 启动参数、AppImage 解包及应用配置说明见
[桌面安装说明](desktop-install-notes.md)。Unity 的授权、容器支持与
root 边界见 [Unity 安装说明](unity.md)。
Web 独立组件与成品验证的区别见 [Web 工具说明](web-apps.md)，
本次固定镜像的运行和发布结果见 [发布记录](release-validation.md)。

## 参考资料

- [桌面软件官方发布与校验来源](desktop-install-notes.md#official-references)
- [Unity 官方文档及发布来源](unity.md#参考资料)
- [Vue 官方文档](https://vuejs.org/guide/introduction.html)
- [React 官方文档](https://react.dev/learn)
- [drawDB 官方仓库](https://github.com/drawdb-io/drawdb)
- [Stirling PDF 官方发布](https://github.com/Stirling-Tools/Stirling-PDF/releases/tag/v2.14.3)
- [Ubuntu Noble 软件包目录](https://packages.ubuntu.com/noble/)

# 软件清单与验收边界

本表对照用户更新后的清单。默认镜像目标为 Ubuntu 24.04、Linux amd64、
root 桌面。n8n、Dify 已从本轮范围移除；Unity Hub 与 Editor 默认安装，
UE5 保留为后续补装。

表中的命令与 URL 是源码定义的安装入口，**不能据此认定软件已实际运行成功**。
“待镜像验收”表示本表编写时没有该软件的完整容器 GUI 操作证据；后续通过项
应由构建、smoke test 和单项任务日志单独记录。

| 类别 | 软件／工具 | 默认安装方式 | 命令或容器内 URL | 当前验收边界 |
| --- | --- | --- | --- | --- |
| CLI | Git | Ubuntu APT | `git` | 已定义安装与命令检查；待镜像验收 |
| CLI | 7-Zip | Ubuntu `7zip` | `7zz` | 已定义安装与命令检查；待镜像验收 |
| CLI | zip、unzip | Ubuntu APT；去除重复 zip | `zip`、`unzip` | 已定义安装与命令检查；待镜像验收 |
| CLI | aria2 | Ubuntu `aria2` | `aria2c` | 已定义安装与命令检查；待镜像验收 |
| CLI | nano | Ubuntu APT | `nano` | 已定义安装与命令检查；待镜像验收 |
| CLI | Python | Ubuntu Python 3.12、pip、venv | `python`、`python3`、`python3 -m venv .venv` | 系统 Python 保留；项目依赖使用项目虚拟环境 |
| CLI | Rust | 官方 rustup，默认 stable | `rustc`、`cargo`、`rustup` | 构建检查版本；实际工具链写入清单，stable 不是固定版本 |
| CLI | Node.js／npm | 官方 Node.js 24.20.0 归档 | `node`、`npm` | 增补 npm 所需运行时；构建验证校验和及版本 |
| CLI | FFmpeg | Ubuntu APT | `ffmpeg` | 已定义安装与命令检查；待音视频任务验收 |
| 网页开发 | Vue | 固定依赖的 Vue 3.5.42＋Vite 示例项目 | `free-desktop-web open vue`；`http://127.0.0.1:5173` | 源码、锁文件和构建步骤已定义；待容器浏览器交互验收 |
| 网页开发 | React | 固定依赖的 React 19.2.8＋Vite 示例项目 | `free-desktop-web open react`；`http://127.0.0.1:5174` | 源码、锁文件和构建步骤已定义；待容器浏览器交互验收 |
| 浏览器 | Chrome | 官方固定 DEB、官方签名 APT 源 | `google-chrome` | URL／SHA256 已核验；root 启动包装；待真实窗口验收 |
| 浏览器 | Firefox | Mozilla 官方固定 DEB | `firefox` | 避开 Ubuntu Snap 过渡包；待真实窗口验收 |
| 浏览器 | Edge | 官方固定 DEB、官方签名 APT 源 | `microsoft-edge` | URL／SHA256 已核验；root 启动包装；待真实窗口验收 |
| 文档处理 | LibreOffice | Ubuntu APT | `libreoffice` | smoke test 定义了保存、重开、GUI 窗口与截图；是否通过以日志为准 |
| 文档处理 | WPS | 官方 Linux 12.1.2.28080 DEB | `wps`、`et`、`wpp` | 已完整下载并计算 SHA256；待文档编辑／保存验收 |
| 文档处理 | TeX Live | Ubuntu APT：LaTeX、XeTeX、中文及常用扩展集合 | `pdflatex`、`xelatex`、`latexmk` | 安装常用集合，未安装 `texlive-full`；待编译任务验收 |
| PDF | Stirling PDF | 固定官方 2.14.3 JAR、独立 JRE 与 Python venv | `free-desktop-web open stirling`；`http://127.0.0.1:8080` | 安装器检查嵌入 UI／依赖；默认按需启动，待 PDF 操作验收 |
| 数据库建模 | drawDB | 固定 upstream commit，本地构建并保留对应源码 | `free-desktop-web open drawdb`；`http://127.0.0.1:3000/editor` | ER 图／SQL 结构建模应用；不代表已安装数据库服务器；待交互验收 |
| 数据分析 | Spyder | Ubuntu APT 与系统科学 Python 包 | `spyder` | 保留系统 Python 依赖；待打开编辑器／运行代码验收 |
| 3D 建模 | Blender | Ubuntu APT | `blender` | 已定义安装与命令检查；待 3D 操作验收 |
| 图像编辑 | GIMP＋PhotoGIMP | 官方 GIMP 3.2.4 AppImage 解包，应用 PhotoGIMP 3.1 配置 | `gimp`、`photogimp` | PhotoGIMP 是 GIMP 配置补丁；已核验兼容版本与配置结构，待图像编辑验收 |
| 流程图／SVG 导出 | draw.io | 官方 31.4.4 DEB | `drawio` | URL／SHA256 已核验；root 启动包装；待绘图／导出验收 |
| 矢量绘图 | Inkscape | Ubuntu APT | `inkscape` | 已定义安装与命令检查；待 SVG 编辑验收 |
| CAD | FreeCAD | 官方 1.1.3 AppImage 解包 | `freecad` | Noble APT 无可安装候选，改用官方二进制；待建模验收 |
| 软件开发 | Visual Studio Code | 官方固定 DEB、签名 APT 源 | `code` | root 包装及用户数据目录；待编辑／终端功能验收 |
| 游戏开发 | Unity Hub | 官方 3.21.1 DEB | `unityhub` | 默认安装；待容器 GUI／官方账号激活流程验收 |
| 游戏开发 | Unity Editor | 官方公开 6000.3.23f1 Linux 归档 | `unity-editor` | 默认安装；官方摘要校验，不含许可证及额外平台模块；未证明项目运行成功 |
| 游戏开发 | Unreal Engine 5 | 默认不安装；本地官方 Linux 归档补装 | 仓库脚本 `scripts/install-licensed-editors.sh unreal <归档> <版本>` | 未提供实际归档；补装与运行分别验收，Linux Editor 需非 root 用户 |
| 游戏开发 | Godot | 官方 4.7.2 stable ZIP | `godot` | URL／SHA256 已核验；待项目创建／运行验收 |
| 音频处理 | Audacity | Ubuntu APT | `audacity` | 已定义安装与命令检查；待编辑／播放／导出验收 |
| 视频处理 | Shotcut | Ubuntu APT | `shotcut` | 已定义安装与命令检查；待剪辑／导出验收 |
| 电路设计 | KiCad | Ubuntu APT，包含符号／封装等库 | `kicad` | 已定义安装与命令检查；待原理图／PCB 工作流验收 |
| 电路设计 | LibrePCB | 官方 2.1.1 portable tar.gz | `librepcb`、`librepcb-cli` | 完整下载，官方 SHA256 匹配，结构已核验；待 GUI 工作流验收 |
| 地理与环境 | QGIS | Ubuntu APT，包含 GRASS 插件 | `qgis` | 已定义安装与命令检查；待数据载入／空间分析验收 |
| 地理与环境 | GRASS GIS | Ubuntu APT | `grass` | 已定义安装与命令检查；待 GIS 任务验收 |
| 医学图像 | 3D Slicer | 官方 5.12.3 Linux 归档 | `slicer`、`Slicer` | 官方 SHA512 与 Ubuntu 24.04 依赖已核验；待 3D 图像及 Qt WebEngine 验收 |
| 科学图像 | Fiji | 官方 stable-20260307-1417 ZIP，自带 Java 8 | `fiji`、`ImageJ-linux64` | 完整下载，官方 SHA256 匹配，启动文件已核验；待图像操作验收 |
| 文献管理 | Zotero | 官方 10.0.1 Linux tar.xz | `zotero` | 完整下载并计算 SHA256，结构已核验；待文献导入／保存验收 |

## 支撑组件

镜像还安装 XFCE、Xvfb、D-Bus、PulseAudio、x11vnc、noVNC、中文字体、
Mesa 软件渲染及桌面验收工具。PDF 服务需要的 OCR／转换依赖包括 Tesseract、
Ghostscript、qpdf、Poppler、Calibre、ImageMagick 等；这些是功能依赖，
不作为用户目录新增的推荐软件。

root Chromium／Electron 启动参数、AppImage 解包及应用配置说明见
[桌面安装说明](desktop-install-notes.md)。Unity／UE 的授权、容器支持与
root 边界见 [编辑器安装说明](licensed-editors.md)。

## 参考资料

- [桌面软件官方发布与校验来源](desktop-install-notes.md#official-references)
- [Unity／UE 官方文档及发布来源](licensed-editors.md#参考资料)
- [Vue 官方文档](https://vuejs.org/guide/introduction.html)
- [React 官方文档](https://react.dev/learn)
- [drawDB 官方仓库](https://github.com/drawdb-io/drawdb)
- [Stirling PDF 官方发布](https://github.com/Stirling-Tools/Stirling-PDF/releases/tag/v2.14.3)
- [Ubuntu Noble 软件包目录](https://packages.ubuntu.com/noble/)

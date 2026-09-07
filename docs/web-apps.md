# 本地 Web 软件

镜像构建时安装 Vue/React 开发项目、drawDB 实际应用和 Stirling PDF 核心版。默认以 root 运行，服务按需启动；n8n、Dify 不在本轮镜像范围内。

| 软件 | 固定版本 | 镜像内位置 | 默认地址 |
|---|---|---|---|
| Vue + Vite | Vue 3.5.42 / Vite 8.2.2 / plugin-vue 6.0.8 | `/opt/free-desktop/web-apps/vue-demo` | `http://127.0.0.1:5173` |
| React + Vite | React / React DOM 19.2.8 / Vite 8.2.2 | `/opt/free-desktop/web-apps/react-demo` | `http://127.0.0.1:5174` |
| drawDB | `95cc92ec0f35d30ad2d18eb8480b7ae6df780df8` | `/opt/free-desktop/web-apps/drawdb` | `http://127.0.0.1:3000/editor` |
| Stirling PDF | 2.14.3 核心版，含浏览器 UI | `/opt/stirling-pdf` | `http://127.0.0.1:8080` |

Vue 和 React 是项目级框架环境，包含源码、锁文件、`node_modules` 和预构建 `dist`。镜像启动后不需要再次下载依赖；可直接 `npm run dev` 或 `npm run build`。它们不是另外安装的桌面编辑器。

drawDB 从固定官方提交及其锁文件构建。本项目将 Monaco 编辑器、Bootstrap Icons 和 Font Awesome 改为本地资源，关闭统计与社交嵌入，保留数据库建模、SQL 导入/导出等实际编辑功能。图表保存在浏览器 IndexedDB，持久化时必须保留该浏览器的 profile。远程共享需要另行配置 drawDB 的分享服务器，不在这个单机部署中启用。界面左下角提供 AGPL-3.0 对应源码下载，镜像中也保留完整修改后源码及修改说明。

Stirling 使用官方 `Stirling-PDF.jar`，下载时校验固定 SHA-256，并检查存在浏览器 UI 且不包含 `proprietary` / `saas` 模块。其编译目标是 Java 25，镜像使用固定 Temurin JRE 25.0.4.1+1，放在专用目录，不修改桌面软件使用的系统 Java。ImageMagick 7.1.2-31 从官方 AppImage 提取，运行无需 FUSE。Python 转换工具在 `/opt/stirling-pdf/venv` 单独安装，UNO 只链接 Ubuntu 的桥接模块，不混入整个系统 Python 环境。Stirling 启动时带起独立 profile 的 UNO 服务，退出时一起停止。

## 使用

应用菜单中的 **Vue Development / React Development / drawDB / Stirling PDF** 会先启动服务，等待就绪后打开本地浏览器。也可以运行：

```bash
free-desktop-web open drawdb
free-desktop-web start stirling
free-desktop-web status all
free-desktop-web stop all
```

`free-desktop-web supervise all` 会启动并监督全部四个服务，任一服务退出时返回失败。主镜像的 `ENABLE_WEB_APPS=1` 使用这个模式；默认 `ENABLE_WEB_APPS=0`，避免开机同时占用编译器、JVM 和 LibreOffice 内存。

所有服务默认监听 `127.0.0.1`，在容器桌面浏览器访问。仅修改 `WEB_BIND_ADDRESS=0.0.0.0` 并显式映射所需端口后才可从容器外访问。端口可分别用 `VUE_PORT`、`REACT_PORT`、`DRAWDB_PORT`、`STIRLING_PORT` 覆盖。Stirling 默认堆上限 `2g`，可通过 `STIRLING_JAVA_MAX_HEAP` 修改。日志位于 `/var/log/free-desktop-web/`，服务 PID 及启动时间记录在 `/run/free-desktop-web/`。

## 构建源与验证

Dockerfile 的 `NPM_REGISTRY` 默认 `https://mirrors.huaweicloud.com/repository/npm/`；脚本也接受 `NPM_CONFIG_REGISTRY`，优先于 `NPM_REGISTRY`。`PIP_INDEX_URL` 默认 `https://repo.huaweicloud.com/repository/pypi/simple/`。npm 安装使用 `npm ci`，只重写锁文件中的下载源，保持固定版本和 integrity 校验。Python 直接依赖固定在 `web/stirling/requirements.txt`，构建后保存完整解析版本 `installed-python.txt`；传递依赖并非仓库级全量锁定。

GitHub/Adoptium 构件不属于 apt/npm/pip 源。安装脚本支持 `DRAWDB_URL` / `DRAWDB_SHA256`、`STIRLING_URL` / `STIRLING_SHA256`、`STIRLING_JRE_URL` / `STIRLING_JRE_SHA256`、`STIRLING_IMAGEMAGICK_URL` / `STIRLING_IMAGEMAGICK_SHA256` 环境变量，以便使用保持相同字节内容的内部缓存。修改版本需要同时审查对应源码补丁和 checksum；不使用 `latest` 下载地址。

Stirling 的完整官方许可证以原始字节保存在 `web/stirling/LICENSE.upstream`，旁边的 JSON 记录 `v2.14.3` 官方 GitHub API 来源、Git blob 和 SHA-256。构建先核对版本、长度及 SHA-256，再复制到 `/opt/stirling-pdf/LICENSE`，无需在构建末尾访问 `raw.githubusercontent.com`。升级 Stirling 时必须同步核验并更新这两个许可证文件；许可证内容未作改写。

构建脚本的 `WEB_APPS_INSTALL=PASS` 表示源码构建、构件内容和依赖检查通过，不表示所有图形交互和 PDF 端点已验收。可在成品镜像中运行 `python3 /opt/free-desktop/web/smoke-stirling.py`，验证 PDF 合并及 DOCX 到 PDF 的实际产物。浏览器验证还应覆盖 Vue/React 按钮、drawDB 新建表及 SQL 编辑器。图像格式、OCR 语言、复杂 Office 排版等应按照具体任务再验收，不能由首页 HTTP 200 推断。

2026-09-07 的本地预验证已完成 Vue、React、drawDB 三个项目的真实生产构建。drawDB 在独立 Chrome 会话中成功新建并自动保存一张 MySQL 表，Code 面板显示生成的 DBML；观察到的 18 条请求均为 loopback 或本地 blob，Monaco 主程序、worker、图标及字体均成功从本地加载。这个记录属于 macOS 浏览器加固定源码构建验证；Linux 成品镜像及 Stirling PDF 功能烟测结果应以最终构建证据为准。

## 官方参考（核验日期：2026-09-07）

- [Vue 快速开始](https://vuejs.org/guide/quick-start.html)
- [React 从零构建应用](https://react.dev/learn/build-a-react-app-from-scratch)
- [drawDB 固定源码](https://github.com/drawdb-io/drawdb/tree/95cc92ec0f35d30ad2d18eb8480b7ae6df780df8)
- [drawDB 固定 npm 锁文件](https://github.com/drawdb-io/drawdb/blob/95cc92ec0f35d30ad2d18eb8480b7ae6df780df8/package-lock.json)
- [Stirling PDF 2.14.3 官方发布及构件](https://github.com/Stirling-Tools/Stirling-PDF/releases/tag/v2.14.3)
- [Stirling PDF 2.14.3 Java 构建配置](https://github.com/Stirling-Tools/Stirling-PDF/blob/v2.14.3/build.gradle)
- [Stirling PDF 2.14.3 官方运行依赖](https://github.com/Stirling-Tools/Stirling-PDF/blob/v2.14.3/docker/base/Dockerfile)
- [Stirling PDF 2.14.3 许可边界](https://github.com/Stirling-Tools/Stirling-PDF/blob/v2.14.3/LICENSE)
- [Stirling PDF UNO 启动实现](https://github.com/Stirling-Tools/Stirling-PDF/blob/v2.14.3/scripts/init-without-ocr.sh)
- [Temurin 25.0.4.1+1 官方发布](https://github.com/adoptium/temurin25-binaries/releases/tag/jdk-25.0.4.1%2B1)
- [ImageMagick 7.1.2-31 官方发布](https://github.com/ImageMagick/ImageMagick/releases/tag/7.1.2-31)
- [OCRmyPDF 17.11.0](https://pypi.org/project/ocrmypdf/17.11.0/)、[WeasyPrint 69.0](https://pypi.org/project/weasyprint/69.0/)、[Unoserver 3.7](https://pypi.org/project/unoserver/3.7/)

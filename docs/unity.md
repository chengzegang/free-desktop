# Unity Hub 与 Editor

默认构建公开下载安装 **Unity Hub 3.21.1** 与 **Unity Editor 6.3 LTS 6000.3.23f1**。Hub 安装和 Editor 归档下载不需要登录；账号登录、许可证激活与项目运行验证在容器运行后完成。

## 安装与启动

`scripts/install-unity.sh` 从 Unity 官方 HTTPS 地址安装 Hub 及 Linux x86-64 Editor，保留 Hub 官方 APT 源及独立 `Signed-By` 签名密钥。构建不会登录账号或写入许可证。

| 项目 | 内容 |
|---|---|
| Hub 命令 | `unityhub` |
| Editor 命令 | `unity-editor` |
| Editor 二进制 | `/opt/unity/6000.3.23f1/Editor/Unity` |
| 当前版本目录链接 | `/opt/unity/current` |
| 安装记录 | `/usr/local/share/free-desktop/unity-installation.json` |

在容器桌面打开 Unity Hub，使用自己的账号按官方流程激活适用许可证，并在 Hub 中定位上表中的已安装 Editor。项目应保存在持久化挂载的工作目录中。

官方版本 API 列出的 Editor 下载大小为 4,464,456,072 字节（4.16 GiB），解压大小为 8,657,623,040 字节（8.06 GiB）。这只包含 Editor 归档，没有默认增加 Android、WebGL、iOS 等可选平台 SDK。Hub 下载约 157 MiB。

## 缓存与校验

构建支持 `FREE_DESKTOP_CACHE=/var/cache/free-desktop`：如果此处已有 `Unity-6000.3.23f1.tar.xz` 或 `unityhub_3.21.1_amd64.deb` 则复用，但仍执行摘要校验。Hub 使用官方 APT 索引中的 SHA-256；该 Editor 版本的官方 API 只给 MD5，脚本同时校验该值和本仓库固定的 SHA-256。版本、URL 和对应校验值必须一起修改，不能只改版本标签。

下载中断时会保留 `.part` 文件并请求断点续传；持续无进展或超过总时限时构建失败。失败构建的缓存能否保留取决于构建器，后续重试仍可能需要重新下载。

| 文件 | 摘要 | 来源 |
|---|---|---|
| Hub 3.21.1 amd64 DEB | SHA-256 `fe0fe519114fa704525b144cda8344d434159c821ba74fd420848a23082dbb4a` | Unity 官方 APT 包索引 |
| Editor 6000.3.23f1 Linux TAR.XZ | MD5 `063449fb3435edbfc53c28ae8f2edb56` | Unity 官方版本 API |
| 同一 Editor 归档 | SHA-256 `5eb162c3f56465b0d997581385a9f483ccb046d31bbdec2cb6f4bcc8b30bf378` | 2026-09-07 官方 HTTPS 完整下载后独立实测并复核 |

Editor 的 SHA-256 是仓库复现用的实测摘要，不是 Unity 官方发布的 SHA-256 或签名；可用 `UNITY_EDITOR_SHA256` 为其他版本显式提供新的固定值。

## root、激活与运行边界

容器默认用户保持 **root**。Hub 基于 Chromium，启动入口仅在 UID 0 时增加 `--no-sandbox`，不修改全局系统沙箱配置。Editor 启动入口调用原始二进制。

Unity 6.3 的官方要求包括 Ubuntu 24.04、Linux x64、满足要求的图形驱动与桌面会话；官方支持范围明确排除容器环境。本镜像提供安装和集成，不能据此宣称 Unity 在容器中受官方支持。激活通过用户自己的 Unity 账号及官方流程完成；不把账号、token 或许可证写进镜像构建参数。

安装记录保留 `license_activated: false` 与 `editor_gui_validated: false`。它记录构建时的状态，不能把文件安装成功等同于已激活或完成 GUI 验收。实际使用需要分别确认许可证、编辑器版本、图形初始化、新建/打开项目、保存、重启后恢复；仅检查命令存在或版本号不代表项目工作流已验证。

## 参考资料

- [Unity 官方 Linux Hub 安装说明](https://docs.unity.com/en-us/hub/install-hub-linux)
- [Unity 官方编辑器安装管理](https://docs.unity.com/hub/install-editors)
- [Unity 6000.3.23f1 官方发布页](https://unity.com/releases/editor/whats-new/6000.3.23f1)
- [Unity 官方公开 Editor 版本 API](https://services.api.unity.com/unity/editor/release/v1/releases?version=6000.3.23f1&architecture=X86_64&platform=LINUX)
- [Unity 官方 APT 包索引](https://hub.unity3d.com/linux/repos/deb/dists/stable/main/binary-amd64/Packages)
- [Unity 6.3 官方系统要求与容器支持边界](https://docs.unity3d.com/6000.3/Documentation/Manual/system-requirements.html)

核查日期：2026-09-07。官方文档、Hub APT 索引及 Editor API 已匿名读取，完整 Editor 归档的 MD5 和 SHA-256 已复核；实际构建与运行结果以仓库验收记录为准。

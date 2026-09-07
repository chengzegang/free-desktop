# Unity 的运行激活与 Unreal Engine 补装入口

**默认构建公开下载安装 Unity Hub 3.21.1 与 Unity Editor 6.3 LTS 6000.3.23f1；UE5 只保留本地补装入口。** Unity Hub 安装和 Editor 归档下载不需要登录；使用 Editor 的账号登录、许可证激活与项目运行验证是另外的运行步骤。用户没有本地安装包，并不妨碍安装公开可下载的 Unity 软件。

## Unity 默认安装

`scripts/install-unity.sh` 从 Unity 官方 HTTPS 地址安装 Hub 及 Linux x86-64 Editor，保留 Hub 官方 APT 源及独立 `Signed-By` 签名密钥。不会登录账号或写入许可证。启动命令为 `unityhub`、`unity-editor`；编辑器目录为 `/opt/unity/6000.3.23f1/Editor/Unity`，`/opt/unity/current` 指向该版本。可以在 Hub 中定位此已安装的 Editor。

官方版本 API 列出的 Editor 下载大小为 4,464,456,072 字节（4.16 GiB），解压大小为 8,657,623,040 字节（8.06 GiB）。这只包含 Editor 归档，没有默认增加 Android、WebGL、iOS 等可选平台 SDK。Hub 下载约 157 MiB。

构建支持 `FREE_DESKTOP_CACHE=/var/cache/free-desktop`：如果此处已有 `Unity-6000.3.23f1.tar.xz` 或 `unityhub_3.21.1_amd64.deb` 则复用，但仍执行摘要校验。Hub 使用官方 APT 索引中的 SHA-256；该 Editor 版本的官方 API 只给 MD5，脚本同时校验该值和本仓库固定的 SHA-256。版本、URL 和对应校验值必须一起修改，不能只改版本标签。

Editor 固定 SHA-256 为 `5eb162c3f56465b0d997581385a9f483ccb046d31bbdec2cb6f4bcc8b30bf378`，于 2026-09-07 从官方 HTTPS 完整下载的 `Unity-6000.3.23f1.tar.xz` 实测并复核。归档另以官方 API 的 MD5 `063449fb3435edbfc53c28ae8f2edb56` 校验。此 SHA-256 是仓库复现用的实测摘要，不是 Unity 官方发布的 SHA-256 或签名；可用 `UNITY_EDITOR_SHA256` 为其他版本显式提供新的固定值。

`/usr/local/share/free-desktop/unity-installation.json` 记录包版本和摘要，同时保留 `license_activated: false` 与 `editor_gui_validated: false`。它证明安装步骤的结果，不把安装成功等同于已激活或完成 GUI 验收。

## UE5 与额外版本的本地补装

`scripts/install-licensed-editors.sh` 接收用户自行从官方渠道获得的 Linux x86-64 TAR/ZIP 安装包，解压到 `/opt/licensed-editors/<editor>/<version>/payload`，检查目录结构和 Linux ELF 文件头，并生成 `launch` 与 `installation.json`。脚本不会执行安装包中的脚本，不会读取账号凭据或自动激活许可证。版本参数只是用户指定的目录标签，不能代替二进制版本验证。

该入口主要用于当前没有公开安装包的 UE5，也允许另行提供 Unity 归档安装其他版本，不替换默认 Unity 6.3 LTS。

支持的布局：

| 编辑器 | 归档内必须存在的文件 | 范围 |
|---|---|---|
| Unity | `Editor/Unity`（允许外层版本目录） | 完整 Linux Editor 归档；不支持仅有模块、Windows/macOS 安装程序 |
| Unreal Engine | `Engine/Binaries/Linux/UnrealEditor`（允许外层版本目录） | Epic 官方 Linux 预编译归档；不自动编译源码 |

## 在运行中的容器补装

先将官方归档放到宿主机目录，例如 `/srv/editor-installers/`，启动容器时只读挂载为 `/installers`。以下使用已有容器名 `free-desktop`，版本号应换成真实安装包对应版本；不应把安装包、凭据或许可证复制进公开 Git 仓库。

```bash
# 如需持久保留补装结果，在创建容器时增加这些挂载：
# --mount type=bind,src=/srv/editor-installers,dst=/installers,readonly
# --mount type=volume,src=free-desktop-editors,dst=/opt/licensed-editors

# 在容器终端中，从仓库目录运行：
/usr/local/bin/install-licensed-editors.sh unity /installers/Unity.tar.xz 6000.0.0f1
/usr/local/bin/install-licensed-editors.sh unreal /installers/Linux_Unreal_Engine.zip 5.6

# 若有从可信来源单独获得的摘要，应附加：
# --sha256 <64位SHA256摘要>
```

不带 `--sha256` 时仅计算并记录归档摘要，不代表验证了下载来源。同版本目录已存在时脚本会拒绝覆盖；重新安装请使用新的目录标签。`--install-root /workspace/editors` 可改变存放位置。脚本依赖 Ubuntu 24.04 自带的 `/usr/bin/python3`（3.12），不依赖项目虚拟环境。

解压使用 TAR 的 `data` 过滤器，ZIP 拒绝路径越界、特殊设备及跨目录链接；失败会清理临时安装目录。输入仍应是用户信任的官方完整归档，因为解压布局检查不是软件来源认证。

## 默认 root 与编辑器运行边界

容器默认用户保持 **root**。补装脚本不会更改 Dockerfile 的 `USER`、替换容器入口或自动切换到普通用户。

Unity 6.3 的官方要求包括 Ubuntu 24.04、Linux x64、满足要求的图形驱动与桌面会话；官方支持范围明确排除容器环境。本镜像提供安装和集成，不能据此宣称 Unity 在容器中受官方支持。Hub 基于 Chromium，入口仅在 UID 0 时增加 `--no-sandbox`，不修改全局系统沙箱配置。激活通过用户自己的 Unity 账号及官方流程完成；不把账号、token 或许可证写进镜像构建参数。

Linux Unreal Editor 有拒绝 root 权限运行的既有行为，因此 `unreal/.../launch` 遇到 UID 0 会退出并说明原因；不会打补丁绕过引擎限制。当前没有实际 UE 安装包，未对用户后续选定版本做运行复核。若后续需要运行 UE，需明确创建普通用户，并为该用户配置可写的项目、缓存、编辑器目录和图形会话。这是 UE 的单独运行要求，不改变整个镜像默认 root 的约定。

仅在已补装后、确实需要运行 UE 时，可在容器内显式准备用户（示例 UID 1001 须先确认未占用）：

```bash
useradd --create-home --uid 1001 --shell /bin/bash unreal
install -d -o unreal -g unreal /workspace/unreal-projects
# Engine 会产生派生数据或构建文件；只授权该版本目录。
chown -R unreal:unreal /opt/licensed-editors/unreal/5.6
```

随后在已为 `unreal` 配好 GPU/显示权限的会话内运行 `/opt/licensed-editors/unreal/5.6/launch`。root 的桌面会话不会因此自动授予普通用户显示权限，具体配置需要单独验收。无需为了补装归档执行以上用户创建步骤。

## 验收边界

UE5 等本地补装产生的 `installation.json` 明确记录 `runtime_validated: false` 与 `license_activated: false`。补装完成只表示文件布局和 ELF 头检查通过。未来至少需要分别验证官方授权、编辑器版本、图形初始化、新建/打开项目、保存、重启后恢复；UE 的测试必须使用普通用户。公开部分镜像的 smoke test 不把未补装的 UE5 或未激活的 Unity 项目工作流记作通过。

## 参考资料

- [Unity 官方 Linux Hub 安装说明](https://docs.unity.com/en-us/hub/install-hub-linux)
- [Unity 官方编辑器安装管理](https://docs.unity.com/hub/install-editors)
- [Unity 6000.3.23f1 官方发布页](https://unity.com/releases/editor/whats-new/6000.3.23f1)
- [Unity 官方公开 Editor 版本 API](https://services.api.unity.com/unity/editor/release/v1/releases?version=6000.3.23f1&architecture=X86_64&platform=LINUX)
- [Unity 官方 APT 包索引](https://hub.unity3d.com/linux/repos/deb/dists/stable/main/binary-amd64/Packages)
- [Unity 6.3 官方系统要求与容器支持边界](https://docs.unity3d.com/6000.3/Documentation/Manual/system-requirements.html)
- [Epic 官方 Linux Development Quickstart：账号、ZIP 安装包及执行路径](https://dev.epicgames.com/documentation/unreal-engine/linux-development-quickstart-for-unreal-engine)
- [Epic 官方论坛：Linux root 权限拒绝运行行为的历史说明](https://forums.unrealengine.com/t/code-cannot-be-executed-with-root-privileges-under-linux-why/330872)
- [Python 官方 TAR 解压过滤器](https://docs.python.org/3/library/tarfile.html#extraction-filters)

核查日期：2026-09-07。官方文档、Hub APT 索引及 Editor API 已匿名读取；实际构建与运行结果以仓库验收记录为准。

# 在 DSW 上使用和验证镜像

本次使用 `innovator-cpu-only` 上的原生 amd64 Docker Engine。宿主系统不需要更换镜像或重启。
DSW 的非交互 shell 未将 Docker 客户端放入 PATH，因此使用已经验证的客户端绝对路径。

```bash
ssh innovator-cpu-only
DOCKER=/mnt/workspace/chengzegang/free-desktop-validation-20260907/bin/docker
IMAGE=pai-wl-acr-registry-vpc.cn-wulanchabu.cr.aliyuncs.com/computer-use-agent/free-desktop@sha256:fefe9543bfe05037a5fe0e2f9cf6ed9256c1e94b45ffed96cfff4340a93e2670
"$DOCKER" --host unix:///var/run/docker.sock pull --platform linux/amd64 "$IMAGE"
"$DOCKER" --host unix:///var/run/docker.sock image inspect "$IMAGE" \
  --format '{{.Id}} {{.Os}}/{{.Architecture}} user={{.Config.User}}'
```

上述 pull 使用 DSW 现有的默认 Docker 登录配置。若凭据过期，在 DSW 自己的终端执行
`"$DOCKER" login pai-wl-acr-registry-vpc.cn-wulanchabu.cr.aliyuncs.com`，按提示输入，
不要把密码、token 或 Docker 配置文件发到聊天或提交到仓库。
任务目录的 `docker-config` 只用于构建插件，不是本次发布使用的认证配置。

启动一个桌面实例，端口仅绑定 DSW 的 loopback：

```bash
"$DOCKER" --host unix:///var/run/docker.sock run -d \
  --name free-desktop-demo --platform linux/amd64 \
  --cpus 4 --memory 8g --shm-size 2g --pids-limit 2048 \
  -p 127.0.0.1:16080:6080 "$IMAGE"
"$DOCKER" --host unix:///var/run/docker.sock logs --tail 80 free-desktop-demo
"$DOCKER" --host unix:///var/run/docker.sock inspect free-desktop-demo \
  --format '{{.Image}} {{.State.Health.Status}}'
```

在自己的电脑另开终端建立 SSH 转发：

```bash
ssh -N -L 16080:127.0.0.1:16080 innovator-cpu-only
```

然后打开 [noVNC](http://127.0.0.1:16080/vnc.html?autoconnect=true&resize=remote)。
默认 root，软件源与 [README](../README.md#软件源) 一致；运行参数可用 `-e` 覆盖对应变量。
此演示命令未挂载持久卷，需保存的项目请自行配置数据卷或宿主目录绑定。

完成演示后，仅清理这个自己创建的容器：

```bash
"$DOCKER" --host unix:///var/run/docker.sock rm -f free-desktop-demo
```

关闭对应 SSH 转发终端即可关闭本地转发。本次实际镜像身份、验收结果与资源清理见 [发布记录](release-validation.md)。

参考：[阿里云 DSW 使用 Docker](https://help.aliyun.com/zh/pai/using-docker-in-dsw)。

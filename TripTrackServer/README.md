# TripTrack 接收器更新

适用于已部署 A+ 接收器的 Ubuntu 24.04 主机，依赖系统 Python 3.12、OpenSSL 3 和 systemd。更新器只在管理员执行命令时运行。保留原来的收件范围、队列和周检，不会启动模型任务。

## 日常使用

在没有手动投递、模型作业或在途任务时执行。更新期间收件服务会短暂重启。

```sh
sudo triptrack-update check
sudo triptrack-update update
```

`check` 只取清单和签名。直接执行 `update` 也会检查，已是最新版时只复核本地状态。下载或验签失败会保留当前版本。使用 `sudo triptrack-update rollback` 离线回到上次切换前的代码。启动检查失败会自动回退。如果显示切换中断，先执行 `rollback` 恢复中断前状态，再重新检查。回退不会降低已接受的最高版本和构建号。

## GitHub 连通性

更新器先向 [GitHub 官方 API](https://docs.github.com/en/rest/releases/releases#get-the-latest-release) 获取最新稳定标签，一次运行固定同一版本。优先下载指定版本的文件。遇到连接超时、限流或服务临时故障时，改用 [GitHub 资产 API](https://docs.github.com/en/rest/releases/assets#get-a-release-asset) 获取同一文件。元数据请求本身不可用时保留 `latest/download` 路径。无需第三方镜像，不传账号或仓库令牌。

两条下载路径都要求本机公钥验签、标签一致、包长和 SHA-256 匹配。校验失败立即停止，不换源重试。若所有官方入口都不可用，保留现有版本。Build 16 标签内首次发布的引导工具仍使用旧入口，安装更新命令请使用包含备用路径的最新主分支，并独立核实来源。接收器发行 ZIP 和原签名保持不变。

## 首次配置更新器

先通过可信管理通道独立核对更新器和签名公钥，确认接收器位于 `/opt/triptrack-a`，配置目录已存在且归 root 所有。在可信源码根目录运行一次，不要重跑接收器首次安装脚本。

```sh
sudo install -o root -g root -m 0600 TripTrackNative/Tools/update-public-key /etc/triptrack-a/update-public-key
sudo install -o root -g root -m 0755 TripTrackServer/update.py /usr/local/sbin/triptrack-update
```

更新器只接受[固定仓库的最新发布](https://github.com/zengxuanliu2005/triptrack/releases/latest)。先用固定的 Ed25519 公钥校验 `TripTrack-update.json` 原始字节和 `TripTrack-update.sig`，再到对应标签下载服务器 ZIP，检查长度、SHA-256 和逐个成员。更新包不能更换公钥或更新器。

`/opt/.triptrack-updates` 由 root 独占，保留状态和切换前的代码副本。切换使用同一文件系统的原子目录交换。不要删除状态、直接改动安装目录或将备份上传至公开仓库。保留原目录中的四个本地辅助脚本，未识别的文件、链接或权限异常都会阻止切换。重启后检查服务、套接字、定时器和一条无效本地请求的拒绝应答。更新器不改 systemd 单元、凭据、SQLite 或外部资料，也不迁移或回退业务数据。

## 离线测试与打包

在源码根目录执行，测试使用临时密钥、合成资料和模拟服务。测试所用 `openssl` 需支持 Ed25519。输出路径须尚不存在。

```sh
python3 -B -m unittest discover -s TripTrackServer -v
python3 TripTrackServer/package.py TripTrack-Server-0.8.2-16.zip
```

包内只有 `TripTrackLab/Shortcuts` 的校验器、两份 schema 和 10 个服务端模块。打包时去掉 `tickets.py` 中的 Mac 客户端，核对审核后的文件摘要，公开源码也能重建相同 ZIP。变更源码时先检查公开范围和向后兼容，再更新 `package.py` 内的对应摘要。发布方按实际版本命名，另签完整清单。私钥只留在签名端。

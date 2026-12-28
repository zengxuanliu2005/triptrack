# TripTrack

用 Mac 规划旅行，在 iPhone 上查路线、记账和记录，回家后整理照片、复盘开销。面向个人使用，资料先保存在本机。

[下载最新版本](https://github.com/zengxuanliu2005/triptrack/releases/latest) · [非商业许可](LICENSE) · [规划工具](TripTrackNative/Contracts/CLI.md) · [服务器更新](TripTrackServer/README.md)

## 下载与更新

| 平台 | 首次使用 | 后续更新 |
|---|---|---|
| Mac | Apple Silicon，macOS 14 或更新版本。下载 Mac ZIP，解压后使用 TripTrack.app。当前为 ad-hoc 签名，未经 Apple 公证。系统拒绝运行时可审阅源码后自行构建。 | 在「TripTrack」菜单点「检查更新…」。自动检查默认关闭，可手动打开。Sparkle 验证更新源和安装包签名。 |
| iPhone | iOS 17 或更新版本。IPA 不带个人开发证书，须在自己的 Mac 上签名安装。 | 在「个人 → 设置」查看构建号并检查新版本。将发布页分享给 Mac，用原账户与相同 App 标识覆盖安装。验签和续签各自独立。 |
| Linux | 可选的实验性收件服务。本次提供既有 Ubuntu 接收器的升级包，不包含已配置主机、账号和凭据。 | 安装独立的更新命令和可信公钥后，管理员运行 `sudo triptrack-update check` 或 `sudo triptrack-update update`。可用 `rollback` 离线回退。 |

## 数据范围

- Mac 负责计划与审核，iPhone 支持三档行程视图、打卡、跨天移动、站间交通费、图文与撤销。CLI 与 MCP 可以准备候选，正式采用由用户决定。
- 在 Mac「同步与备份」导出单趟旅行包。请保留整个 `.triptrackpkg` 目录。检查与恢复会核对文件并创建独立旅行。包未加密，请勿公开。旧 JSON 仅含结构与索引，原件和票据需另存。
- 远程存储为可选的南大 Box 试验适配，需自行配置。离线使用无需部署 ECS。收件服务只处理固定合成编号，不能直接用来托管私人攻略。分析默认关闭。
- 当前是验证版本。大规模真实照片、长时间离线和 iPhone 独立续签尚未完成出行验收。请保留重要资料的独立备份。

## 从源码构建

使用 Apple Silicon Mac、完整 Xcode 和 Python 3。已在 Xcode 26.3 测试。依赖下载脚本固定版本并核对 SHA-256。首次运行需要访问 GitHub。

```sh
cd TripTrackNative
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./Tools/bootstrap.sh
swift test
./Tools/build.sh
python3 -B Tools/check-cli.py
./Tools/build-phone.sh
```

构建产物位于 `TripTrackNative/build/`。版本源是 `Tools/build-version`。Mac 应用内置命令行工具，在设置中可复制 MCP 启动命令。使用 [triptrack-plan](TripTrackNative/Skills/triptrack-plan/SKILL.md) 前请检查路径与可访问的旅行范围。

## 发布信任与许可

官方发版通过签名的 `appcast.xml` 及 `TripTrack-update.json` 分发。清单的分离签名是 `TripTrack-update.sig`。独立核对可信公钥后再使用更新器。构建分支版本时，请配置自己的发布地址和更新密钥。

TripTrack 原创代码与文档以 [TripTrack Non-Commercial License 1.0](LICENSE) 提供。允许非商业使用、修改和再分发，须保留许可与版权声明。商业使用须事先取得书面授权。此许可基于 MIT 风格，增加了非商业限制。第三方组件分别适用 [GRDB](ThirdParty/GRDB.swift-LICENSE.txt) 与 [Sparkle](ThirdParty/Sparkle-2.11.1-LICENSE.txt) 的许可。示例材料中的外部链接指向各自的公开来源。

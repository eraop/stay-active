# Stay Active

[English](README.md) | **简体中文**

一个很小的 macOS 菜单栏软件，让电脑保持活跃。你离开时它会像你一样移动鼠标，让系统和所有应用都认为你在使用电脑：不启动屏保、不锁屏，会检测活动的应用也保持"在线"。支持定时自动关闭，避免电脑一直不锁屏。

## 原理

- 开启期间阻止显示器因空闲而睡眠。
- 键盘鼠标空闲满 1 分钟后，把鼠标移动 1 像素再移回，效果等同于你操作了电脑：同时重置系统空闲计时（`HIDIdleTime`）和各应用读取的最近输入时间。你在用电脑时不会动鼠标。
- **Auto Turn Off**：30 分钟 / 1 / 2 / 4 / 8 小时后，或在指定时间自动关闭（默认 8 小时后）。

## 安装

1. 在 [Releases](https://github.com/eraop/stay-active/releases) 下载 `StayActive-<版本>.zip` 并解压。
2. 打开 **Stay Active**。软件使用自签名证书、未经苹果公证，如被拦截，到「系统设置 → 隐私与安全性」点「仍要打开」。
3. 点 **Move to Applications**。
4. 点菜单栏咖啡杯 → **Turn On** → **Open Settings**，在「辅助功能」里打开 Stay Active。退出并重新打开 Stay Active 后再开启。

更新后无需重新授权「辅助功能」。从 1.0.2 及更早版本升级时，需要在「辅助功能」里删掉 Stay Active 再重新添加一次。

## 菜单说明

| 项目 | 含义 |
|---|---|
| ● On / ○ Off | 当前状态（实心杯子为开启） |
| Auto off | 什么时候自动关闭 |
| System idle | 距离上次键鼠操作的秒数，开启时应保持在 60 左右以内 |
| Accessibility | 必需：未授权时无法开启，运行中失去授权会自动关闭 |
| Last nudge | 上次移动鼠标的时间，以及是否成功重置空闲计时 |
| Version | 当前安装的版本号和构建号 |
| View Log | 打开 `~/Library/Logs/StayActive.log`（关闭时清空） |

## 开发

需要 macOS 13 及以上和 Xcode 命令行工具。

```bash
scripts/build.sh                 # 生成 "dist/Stay Active.app" 和 dist/StayActive-<版本>.zip
scripts/make_icon.sh             # 重新生成 Resources/AppIcon.icns
```

生成的目录（已被 Git 忽略，可以随时删除，脚本会重新生成）：

| 目录 | 内容 |
|---|---|
| `build/` | 中间文件：各架构的二进制和图标集 |
| `dist/` | 构建产物：`Stay Active.app`、`StayActive-<版本>.zip` 及其 `.sha256` |

### 签名

所有构建都用同一张自签名证书签名，这样升级后 macOS 会保留「辅助功能」授权。`scripts/make_signing_cert.sh` 只需运行一次，在 `~/.stay-active-signing` 生成 `signing.p12` 和 `signing.password`；请妥善保管并备份，换证书会让所有用户重新授权一次。`scripts/build.sh` 会自动使用它（也可以用 `SIGNING_P12` 和 `SIGNING_PASSWORD` 指定），找不到时退回 ad hoc 签名并给出警告。

CI 从仓库 secrets 读取证书：`SIGNING_CERT_P12`（`signing.p12` 的 base64）和 `SIGNING_CERT_PASSWORD`；缺少时发布会失败。

### 发布新版本

版本号在 `scripts/build.sh`（`APP_VERSION`、`BUILD_VERSION`）。

```bash
scripts/bump_version.sh 1.0.1    # 设置 APP_VERSION，BUILD_VERSION 自动加 1
```

提交并推送到 `main`。[工作流](.github/workflows/build.yml)会构建每次推送和 PR；如果 `APP_VERSION` 对应的 tag 还不存在，就自动打 tag 并发布 GitHub Release，附带 zip 和 SHA-256。

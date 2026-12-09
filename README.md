# 芒多（MangoDuo）

原生 SwiftUI 打造的第三方芒果TV客户端，专为 **iPhone Duo 折叠屏**（以及 iPad / 普通 iPhone）深度适配。

设计理念参考开源项目 [DouDuo（抖多）](https://github.com/81199000/DouDuo) 与 [GuoDuo（果多）](https://github.com/81199000/GuoDuo)，基于 **iOS 27.1 SDK** 构建，支持 120Hz ProMotion、无黑边内屏展开、物理折痕避让与半折叠悬停操控台。

---

## 核心特性

### 1. iPhone Duo 四种姿态深度适配（iOS 27.1 SDK）
- **内屏展开横屏（$890 \times 626\text{ pt}$）**：首页自动扩展为 5 列自适应大海报瀑布流；播放页采用左侧约 66% 影院画面 + 右侧 34% 选集/弹幕/评论常驻分栏，支持一键清屏展开全屏。
- **半折叠悬停态（`DeviceHinge` + `reservedRegions(kind: .division)`）**：严格沿物理折痕切分——**折痕上方**纯净影院播放 + 环境光 + 弹幕，**折痕下方**切换为 `TabletopControlDeck`（大触控进度条、快进/快退 15 秒、倍速、画中画、选集与评论），零控件压折痕。
- **内屏展开竖屏 & 外屏折叠态**：播放会话由根层 `PlaybackSessionStore` 长期持有，**开合屏幕瞬间无缝续播、不黑屏、不丢失进度**。
- **内置折叠屏调试层**：可在「设置 → 显示折痕避让与铰链调试层」中实时查看 `division` 折痕区与铰链角度。

### 2. DouDuo 同款混合架构 + 双引擎播放兜底
- **原生 SwiftUI + 隐藏 `WKWebView` 宿主页桥接**：复用本机 `WKWebsiteDataStore.default()` 官方网页登录态（扫码 / 手机号登录自己的芒果TV账号），免去脆弱的硬编码加密逆向。
- **双引擎播放器**：
  - **引擎一（原生 `AVPlayer`）**：支持 120Hz 手势（横滑快进预览、长按 2x 倍速、双指捏合铺满/原始比例）、实时取色黑边环境光、120Hz SwiftUI `Canvas` 防重叠弹幕、系统画中画 PiP、AirPlay 投屏、后台音频与锁屏控制。
  - **引擎二（净化 WebKit 播放器自动兜底）**：遇到 FairPlay / DRM 强加密剧集或 3.5 秒内未起播时自动切换至去导航/去弹窗的纯净 WebKit 播放面，并继续保留下屏/右屏原生选集与评论面板。

---

## Windows 电脑构建与安装指南（无需 Mac）

本项目已配置 **GitHub Actions (`xcode-27`)** 云端自动编译打包流程，Windows 用户按以下步骤即可拿到未签名 `.ipa` 并装到 iPhone Duo：

### 第一步：推送代码到 GitHub 云端自动编译
1. 在 GitHub 上新建一个仓库（建议 Public，免费享受 macOS `xcode-27` Actions 构建额度）。
2. 在本目录执行：
   ```powershell
   git init
   git add .
   git commit -m "Initial MangoDuo iPhone Duo client"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/MangoDuo.git
   git push -u origin main
   ```
3. 打开 GitHub 仓库的 **Actions** 页面，等待 **Build MangoDuo Unsigned IPA** 工作流跑完（约 3~5 分钟）。
4. 在本次构建底部的 **Artifacts** 中下载 `MangoDuo-unsigned-ipa`，解压得到 `MangoDuo-unsigned.ipa`。
   *(如果打上标签如 `git tag v0.1.0 && git push origin v0.1.0`，还会自动生成 GitHub Release 并附带 `.ipa`。)*

### 第二步：在 Windows 上签名安装到 iPhone Duo
任选以下两种免费/常用方式之一：
- **方式一：OneDuo（一键签，推荐）**
  1. 从 [oneduo.app](https://oneduo.app) 下载 Windows 版一键签。
  2. 数据线连接 iPhone Duo，拖入 `MangoDuo-unsigned.ipa`，登录自己的 Apple ID 一键签名安装（7 天自动续签）。
- **方式二：Sideloadly**
  1. 在 Windows 安装并打开 [Sideloadly](https://sideloadly.io/) 与 iTunes（官网版）。
  2. 连上 iPhone Duo，拖入 `MangoDuo-unsigned.ipa`，输入 Apple ID 点击 **Start** 签名安装。
- 安装完成后，在 iPhone Duo 上打开 **设置 → 通用 → VPN 与设备管理**，信任你的 Apple ID 开发者证书即可使用。

---

## Mac 本地构建（可选）

需要 **Xcode 27.1+**（iOS 27.1 SDK）与 [XcodeGen](https://github.com/yonaskolb/XcodeGen)：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project MangoDuo.xcodeproj -scheme MangoDuo -destination 'generic/platform=iOS Simulator' build CODE_SIGNING_ALLOWED=NO
```

---

## 免责声明

- 本项目为个人学习与折叠屏设备适配用途的非官方开源客户端，与芒果TV / 湖南快乐阳光互动娱乐传媒有限公司无任何隶属或授权关系。
- 本项目不存储、不分发任何视频内容，**不破解或绕过任何 VIP 会员付费与 DRM 版权保护**。所有账号登录态仅存储在用户设备本地。

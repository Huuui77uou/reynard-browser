# Muse 登录器 1.9.4 — 自动审批（Gecko 版）

辉反馈自动审批没用。1.9.0–1.9.3 把自动批准列为无法保留
（GeckoSession 无 evaluateJavaScript API），设置项保留但不生效。
本版实现它，设置界面不变（L0–L3 原样）。

## 实现方式
- 内置 WebExtension：`browser/Reynard/LauncherOriginal/autoapprove-extension/`
  （manifest.json + content.js），AddGecko.sh 打包时复制到
  GeckoView.framework/Frameworks/extensions/autoapprove/，即
  resource://app/extensions/autoapprove/（与 dist 自带 readerview 同位置、
  同机制）。
- 原生侧 `AddonRuntime.ensureBuiltIn` 安装（SceneDelegate 启动即确保，
  WebController 兜底），content script 仅匹配 muse.ai。
- 开关经 native messaging（port "museAutoApprove"）下发：
  L0 关闭；L1 仅当前观看账号（切号同步）；L2/L3 全部账号。
  与原版 WKWebView 注入版等级语义一致。
- content script 点击逻辑与原版注入 JS 相同：每 1.2 秒扫描
  button/[role=button]，点「始终允许/允许/审核/Approve」等，
  永不点拒绝族与历史。默认关闭，收到 native 启用消息才工作。
- 自动审批开启时首次加载最多等扩展确保 5 秒，避免错过注入；
  关闭时不等待，加载速度与 1.9.3 一致。隔离（gvctx container）
  与代理逻辑未动。

## 改动文件
- 新增 autoapprove-extension/manifest.json、content.js
- WebController.swift：ensureBuiltIn、port 通信、updateAutoApprove 实现
- Store.swift：select 切号同步 L1 状态
- SceneDelegate.swift：启动确保扩展
- browser/Scripts/AddGecko.sh：复制扩展进 framework
- 版本 1.9.4（Reynard.xcconfig、日志标记）

## 待复测
1. 设置里开 L1/L2，触发 muse.ai 审批弹窗，是否自动点「始终允许/允许」
2. L0 时是否不干预；L1 切号后原号是否停止、新号是否生效
3. 隔离与加载速度是否与 1.9.3 一致

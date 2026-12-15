# Muse 登录器 1.9.0 — 原版界面/功能不变，只换 Gecko 内核

## 要求与做法
辉要求：用 Muse 登陆器原版，只替换内核，保留原版功能，界面不变。
本包即按此做：原版 SwiftUI 界面与功能代码原样保留，仅把
WKWebView 换成 Gecko 引擎视图。

## 内核来源（与 mozilla-firefox/firefox 的关系）
- 内核就是 https://github.com/mozilla-firefox/firefox 仓库的 Gecko 引擎，
  版本 162，tag `FIREFOX_162_0_RELEASE`。
- 该仓库不能直接拖进 iOS 工程用：它是引擎源码仓，`mobile/ios` 下只有
  GeckoTestBrowser 测试浏览器，没有现成 iOS GeckoView SDK/预编译包；
  官方 iOS 支持也需补丁适配 iOS 16.2 + TrollStore（JIT/沙盒/Helper 子进程）。
- Reynard（minh-ton/reynard-browser）的 `patches/` 正是基于该源码的
  iOS 适配补丁；我们重建的 dist（`gecko-dist-162`）是该源码
  FIREFOX_162 编译产物（XUL + dylib + 资源），本包引擎即此 dist。
- 嵌入方式：`GeckoRuntime.main` 为进程入口，`GeckoSession` +
  `GeckoView`（UIView）承载页面，Helper appex 为内容子进程，
  TrollStore 私有 entitlements 提供 JIT/no-sandbox。

## 文件对照（本包为覆盖到 fork muse-launcher 分支的增量）
- `browser/Reynard/LauncherOriginal/`：原版登陆器全部界面/功能文件
  （Models/Store/Views/DrawerView/ConfigView/SettingsView 原样，
  仅 3 处引擎相关微调：Store 去 WebKit import、Settings 历史打开
  改 controller.loadURL、Config 代理提示文案更新；
  Views 的 ContentView 内部改名 LauncherContentView 避 Reynard 同名，
  界面不变）。
  `WebController.swift` 为唯一重写文件：对外接口与原版一致，
  内部 WKWebView -> GeckoSession/GeckoView。
- `browser/Reynard/SceneDelegate.swift`：UIHostingController 全屏承载
  原版界面（非 modal 叠加，避 1.8.x 闪退时序）。
- `browser/GeckoView/Session/GeckoSession.swift`：新增 contextId 参数
  （Gecko container），每账号一个 container 做真隔离。
- `browser/Configuration/Reynard.xcconfig`：版本 1.9.0，显示名 Muse 登录器。
- `browser/Reynard/Resources/Info.plist`：补 muselauncher URL scheme。
- `browser/Reynard/Resources/Assets.xcassets/AppIcon.appiconset/`：原版图标。
- 删除旧 `browser/Reynard/Launcher/MuseLauncherHome.swift`（1.8 变通方案）。

## 功能对照
保留：账号列表/侧栏 rail、抽屉、账号增删改/排序/头像/标签、
联合工作组/换号续聊、任务板、共享空间、历史、设置、备份导入导出、
全屏、深浅色界面、下载到 文件/Muse、共享区自动收录、
文件上传（PromptPresenter）、媒体权限、外链返回 Muse、
muselauncher://account/<uuid> 快捷方式。
增强：账号隔离在 iOS 16.2 即为真隔离（Gecko container，
原版 16.2 只能 cookie/localStorage 快照）；代理在 16.2 可用
（原版 16.2 不支持 per-webview 代理），按当前账号切换生效。
无法保留（引擎差异，逐项）：
- 自动批准：原版靠注入 JS 点击「允许」，GeckoView 无 JS 注入 API，
  设置项保留但不生效。
- 页面主题 localStorage 注入：同上，页面 color-scheme 跟随
  overrideUserInterfaceStyle。
- 带账号密码的代理认证：Gecko prefs 无直接入口。
- 删除账号彻底清数据：Gecko 无按 container 清理 API，
  关闭 session 后数据不再使用，整 profile 清理才会抹除。
- 登录态圆点：无 cookie 读取 API，按当前 URL 推断。

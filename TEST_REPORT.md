# 功能测试报告 — iText 1.0.0

测试日期：2026-12-20  
环境：macOS 26.6.1 (25G76), Apple Silicon, Xcode 26.5 / Swift 6.4.2  
被测构建：`dist/iText.app` / `dist/iText.dmg` / `dist/iText.zip`（Universal 2，稳定本地自签名 `iText Local Signing`，`LSUIElement=true`）

## 结论

- 自动测试：**76 个测试，0 失败，0 跳过**（使用 `MENUOCR_SNAPSHOT_DIR=../docs/screenshots` 运行全部用例与界面快照）。
- 未设置 `MENUOCR_SNAPSHOT_DIR` 时：74 个通过，2 个快照用例按条件跳过。
- 界面快照：**9 张 PNG**（结果面板 3 张、偏好设置 4 张、选区遮罩 1 张、状态栏图标 1 张），位于 `docs/screenshots/`。
- 真实能力：Vision 中英文 OCR **通过**；Google 实时翻译 **通过**（gtx 429 时自动回退 clients5）；OCR→翻译端到端 **通过**；PDF 逐页 OCR **通过**；真实屏幕截图裁剪 **通过**（具备屏幕录制权限时）。
- 登录时启动：`SMAppService.mainApp` 注册 **通过**，随后已注销并清理；最终状态为未开启。
- 通用二进制：`lipo -info` 确认 `x86_64 arm64`；arm64 与 x86_64（Rosetta）均可执行 `--version` 输出 `iText 1.0.0`。
- 打包校验：`codesign --verify --deep --strict` **通过**；`hdiutil verify dist/iText.dmg` 校验和有效；DMG 内含 `iText.app` 与 `/Applications` 快捷方式，挂载后应用签名与双架构校验通过。
- 运行时结果窗口：**508 × 537**，主屏右上位置（历史接入确认）。
- 发布产物：`dist/iText.dmg`、`dist/iText.zip`（均包含 Universal 2 的 `iText.app`）。

## 2026-12-18 界面更新

- 左键状态菜单去掉「更多」子菜单：偏好设置…、使用教程…、退出 iText 直接平铺在外层；无结果时不插入空的「识别结果」项，分隔线按实际内容生成。
- 结果面板工具栏去掉「… 更多」菜单：翻译、复制、状态、连续识别、显示原图、自动隐藏、总在最前全部直达；复制按钮无文本时禁用；按钮带悬停反馈与 tooltip。
- 右键服务菜单在「OCR 服务」与「翻译服务」之间增加分隔线。
- 偏好设置账户页四个下拉框统一右对齐；通用页版本号固定读取 `AppInfo.version`（不再受测试宿主 Bundle 版本影响）。
- 翻译结果区的目标语言控件改为「翻译为」+ 胶囊标签与向下箭头，语义更清晰。
- 重新生成界面快照（`docs/screenshots/`）并目视检查通过；`swift test` 76 项全部通过。

## 2026-12-20 签名与屏幕录制授权修复

- 根因确认：此前 `build_app.sh` 使用 `codesign --sign -`（ad-hoc）。ad-hoc 签名的 designated requirement 仅为二进制 `cdhash`，每次重新编译/打包都会变化，导致 TCC 将新构建视为全新应用，屏幕录制等权限每次都需要重新授权。
- 修复签名：新增 `MenuOCR/Scripts/create_signing_cert.sh` 创建固定本地代码签名证书 `iText Local Signing`，`build_app.sh` 使用该证书签名并拒绝 `cdhash`-pinned 的 designated requirement。
- 当前 designated requirement：`identifier "com.kavin.itext-replica" and certificate root = H"ff936985e83b36acf832b78df0b8c6203e18449d"`，跨重建/更新稳定。
- 修复首次授权列表问题：首次点击截图时不再同时弹出应用自己的提示框与 macOS 系统授权框；先调用 `CGRequestScreenCaptureAccess()` 让系统提示显示并将 `iText` 自动注册到屏幕录制列表。后续未授权时再显示引导，包含「打开系统设置」「在 Finder 中显示 iText」按钮，并说明若列表中没有 `iText`，可点击「+」从「应用程序」手动添加。
- `Info.plist` 增加 `NSScreenCaptureUsageDescription`。
- 自动测试：76 个测试通过；`testCaptureWithoutPermissionRequestsSystemPromptThenShowsGuidance` 覆盖首次请求、不叠加弹窗、后续引导与手动添加说明。
- 构建产物重新签名、校验并导出 `dist/iText.dmg`、`dist/iText.zip`。

## 2026-12-19 发布打包

- `MenuOCR/Scripts/build_app.sh` 使用 `swift build -c release --arch arm64 --arch x86_64` 生成 Universal 2 二进制。
- 新增 DMG 打包：`dist/iText.dmg`（UDZO），内含 `iText.app` 与 `Applications -> /Applications`。
- `lipo -info dist/iText.app/Contents/MacOS/iText`：`x86_64 arm64`。
- `arch -arm64 ... --version` 与 `arch -x86_64 ... --version` 均输出 `iText 1.0.0`。
- DMG 挂载验证：`hdiutil verify` 通过；挂载后 `iText.app` 代码签名有效且包含 `x86_64` 与 `arm64` 两架构。
- 仓库仅保留应用源码、测试、构建脚本、测试素材与界面截图。

## 自动测试覆盖

| 测试文件 | 用例数 | 覆盖内容 | 结果 |
| --- | --- | --- | --- |
| `TextPostProcessorTests` | 13 | 行排序、同行合并、换行拼接、连字符还原、分段、中英文间距、全角标点、英文句首大写、URL 保护、空白折叠 | 全部通过 |
| `ServicesTests` | 22 | Google Vision `TEXT_DETECTION`、Google 翻译 429 回退、腾讯 OCR 签名/请求/解析/错误/缺失配置、百度 OCR OAuth、Google/百度/OpenAI 翻译、分块、设置持久化（含腾讯与登录项/提示音）、月度计数、快捷键、文件过滤、图片/PDF 加载、坐标转换 | 全部通过 |
| `AppControllerTests` | 25 | OCR 写剪贴板、面板显示、计数；连续识别追加/替换；翻译开关与语言；失败提示；508×537 面板尺寸；自动隐藏/悬停/总最前；文件加载；注入截图器全流程（含截图提示音回调）；无权限/截图失败；状态菜单平铺与单键 C/S/R；右键分组与分隔线；复制/清空；偏好窗口标题与在屏位置；三页签顺序；不含反馈/关于；UI 快照 | 全部通过 |
| `UIViewsTests` | 11 | 选区拖拽（正向/反向）、单击/Esc 取消、边界裁剪、选区渲染、状态栏图标、右键事件转发、文件过滤、全局热键注册/注销、引擎名称、选区快照 | 全部通过 |
| `LiveIntegrationTests` | 5 | 真实 Vision 中英文 OCR、英文 OCR、真实 Google 翻译、OCR→翻译端到端、真实屏幕截图（需授权） | 全部通过 |

### 回归点

- 腾讯 OCR 签名固定向量：`app_id=10000 & nonce_str=abc123 & time_stamp=1490000000` + `app_key=testkey` → `C3ABC85C586406B02AD288606E3AFBE1`。
- 腾讯 OCR 请求体包含 `app_id`、`nonce_str`、`time_stamp`、`image`、`sign`，不发送 `app_key`。
- Google Vision 请求 feature 为 `TEXT_DETECTION`。
- gtx 返回 429 时自动请求 `clients5.google.com` 并成功解析。
- 状态菜单：`C` / `S` / `R` 无修饰键；无「更多」子菜单；无结果时仅保留必要的分隔线，有结果时「识别结果」位于截图/选文件之后。
- 右键菜单：`OCR 服务` 为禁用标题，后接 Google（G）、识别语言、腾讯（T，未配置时隐藏）、百度（B）、分隔线、系统 Vision、分隔线、`翻译服务` 及 Google/Baidu/OpenAI。
- 结果窗口工具栏直接展示「显示原图 / 自动隐藏 / 总在最前」按钮，无折叠菜单（快照覆盖）。
- 应用名称统一为 `iText`：进程名、菜单“退出 iText”、偏好设置标题 “iText 偏好设置”、CLI `--version` 与 Bundle DisplayName/Name/Executable。
- 主菜单扁平化后保留“偏好设置… / 使用教程… / 退出 iText”，不包含“反馈…”与“关于…”。
- 偏好设置采用自定义顶部页签与完整 `windowBackgroundColor`，窗口加载时校验在屏位置，避免原生 TabView 在 macOS 26 上的透明边角/贴顶问题。

## 端到端证据

### 1. 真实 Vision OCR + Google 翻译

```json
{
  "elapsed_ms": 2948,
  "engine": "系统 Vision",
  "pages": 1,
  "text": "自强不息，厚德载物。\n\nHello World 2026\n\nHow is the weather today?",
  "translation": "自强不息，厚德载物。\n\n你好世界2026\n\n今天的天气如何？"
}
```

测试过程中 `translate.googleapis.com` 曾返回 HTTP 429（自动化请求限流）；本实现自动回退 `clients5.google.com`，上述结果来自回退路径。

### 2. 英文 OCR + 翻译

```json
{
  "elapsed_ms": 1176,
  "engine": "系统 Vision",
  "pages": 1,
  "text": "How is the weather today?",
  "translation": "今天的天气如何？"
}
```

### 3. PDF 逐页渲染 + OCR

```json
{
  "elapsed_ms": 178,
  "engine": "系统 Vision",
  "pages": 1,
  "text": "Hello PDF OCR 2026 Second line here."
}
```

### 4. 不支持的输入类型

对 `.txt` 文件返回退出码 1 与中文错误（由文件过滤路径覆盖）：

```json
{"error": "不支持的文件类型：pdftext.txt"}
```

### 5. 登录时启动

使用打包应用执行：

```text
$ ".../iText" --launch-status
登录时启动：未开启（not enabled）

$ ".../iText" --enable-launch-at-login
登录时启动：已开启
exit=0

$ ".../iText" --disable-launch-at-login
登录时启动：未开启
exit=0
```

- 走的是 `SMAppService.mainApp`，没有生成 `~/Library/LaunchAgents/com.kavin.itext-replica.login.plist`。
- 测试后已注销登录项并确认无残留。
- LaunchAgent 回退路径未触发（SMAppService 在 dist 位置可用），该分支仅做静态编译验证。

### 6. 打包应用启动

- 进程：`/Users/kavin/Coding/itext-replica/dist/iText.app/Contents/MacOS/iText`
- `lsappinfo`：`bundleID="com.kavin.itext-replica"`, `type="UIElement"`
- `CGWindowList`：窗口 `508 × 537`，layer 0
- `codesign --verify --deep --strict`：`valid on disk` / `satisfies its Designated Requirement`
- Info.plist：`CFBundleName = iText`、`CFBundleDisplayName = iText`、`CFBundleExecutable = iText`；`--version` 输出 `iText 1.0.0`
- 偏好设置窗口：`620 × 628`（内容 `620 × 600`）；页签顺序为 `快捷键 / 账户 / 通用`，依次点击可切换对应内容
- 主菜单单元测试检查不包含 `更多`，并确认 `偏好设置… / 使用教程… / 退出 iText` 直接位于外层，无 `反馈…` 与 `关于…`；结果工具栏由快照检查无 `…` 按钮且三个开关可见。
- 偏好设置三页离屏渲染的外框像素检查：除页签下方分隔线外，四边与底部均为统一背景色（无白色/透明缺角）
- 产物：`dist/iText.app`、`dist/iText.dmg`、`dist/iText.zip`

### 7. 界面快照

目录：`docs/screenshots/`

- `result_single.png`：508×537，左图右文，工具栏含复制按钮与绿色“已复制”，右侧为连续识别、显示原图、自动隐藏、总在最前直达按钮
- `result_translated.png`：原文/译文上下分栏，底部「翻译为 + 目标语言」胶囊选择
- `result_text_only.png`：隐藏原图后的单栏布局（380×360），工具栏完整不拥挤
- `preferences.png` / `preferences_shortcut.png` / `preferences_account.png` / `preferences_general.png`：自定义三页签（快捷键 / 账户 / 通用），顶部固定内边距、底部背景完整
- `selection_overlay.png`：截图选区遮罩、选框、尺寸标签
- `status_item.png`：菜单栏图标

## 未能在本机自动化的部分

| 项目 | 原因 | 已做的替代验证 |
| --- | --- | --- |
| 真实鼠标点击菜单栏 / 拖拽文件到图标 | 注入系统输入事件需要「辅助功能」权限 | 菜单构建与动作、右键结构、文件 URL 过滤与 `NSPasteboard` 提取、`handleFiles` 识别均测试通过 |
| 真实按下全局快捷键 | 同上 | Carbon 热键注册/注销成功；默认快捷键与录制模型测试通过 |
| Google Vision / 腾讯 OCR / 百度 OCR / 百度翻译 的真实网络调用 | 没有用户的 API Key/Secret | 请求体、URL、腾讯 MD5 签名、百度 OAuth、返回解析、错误分支、缺失配置分支均由 Mock HTTP 测试通过 |
| 腾讯 OCR 真实识别 | 没有腾讯 AppID/AppKey | 签名固定向量、请求体、响应解析与错误处理通过 |
| 登录时启动的 LaunchAgent 回退 | 本机 SMAppService 注册成功，未进入回退 | 回退代码编译通过；主路径已真实注册/注销 |
| 结果窗口运行时截图 | 本次双显示器环境中窗口位于副屏，`screencapture -l` 报 “could not create image from window” | 使用 AppKit 离屏渲染生成快照；`CGWindowList` 验证真实窗口尺寸与位置 |

# iText

一个常驻 macOS 顶部菜单栏的 OCR 与翻译工具，无主窗口、不占 Dock。

- 应用：`dist/iText.app`（磁盘映像：`dist/iText.dmg`，压缩包：`dist/iText.zip`）
- 源码：`MenuOCR/`
- 测试报告：[`TEST_REPORT.md`](TEST_REPORT.md)
- 界面截图：`docs/screenshots/`

## 安装与运行

1. 打开 `dist/iText.dmg`，将 `iText.app` 拖入 `Applications`。
2. 从「应用程序」启动 `iText`，菜单栏会出现图片 OCR 图标。
3. 首次使用「截图识字」时，系统会弹出屏幕录制授权提示。点击「打开系统设置」，在「隐私与安全性 → 屏幕与系统音频录制」（旧版系统为「屏幕录制」）中开启 `iText`，然后重新启动应用。
   - 正常情况下 `iText` 会自动出现在授权列表中。
   - 如果列表中没有 `iText`，点击列表下方的「+」，选择「应用程序」中的 `iText` 手动添加后开启。
   - 授权后如仍提示无权限，请退出并重新启动 `iText`。
   - 如果本机安装了 iBar 等菜单栏图标管理工具，需要确认图标没有被隐藏。

系统要求：macOS 14 或更高版本。应用为 Universal 2 构建，同时支持 Apple Silicon 与 Intel Mac。

> 应用使用固定的本地自签名证书（`iText Local Signing`）签名，不是 ad-hoc 临时签名；因此屏幕录制权限绑定到稳定的证书身份，重新打包或后续更新后不需要重新授权（系统每月例行的屏幕录制确认除外）。首次从旧的 ad-hoc 构建升级时，需要移除旧的 `iText` 授权条目并重新授权一次。
>
> 当前构建未经过 Apple 公证；如被 Gatekeeper 拦截，请在 Finder 中右键应用并选择「打开」。

## 功能

| 功能 | 说明 |
| --- | --- |
| 截图识字（默认 `⇧⌘1`，菜单 C） | 全屏选区遮罩、尺寸提示、Esc 取消，系统 `screencapture` 裁剪后 OCR |
| 选择图片文件（菜单 S） | 支持多选图片，也支持 PDF（逐页渲染）；全局 `⇧⌘S` |
| 拖拽图片到菜单栏图标 | 自定义状态栏视图接收文件 URL 拖放 |
| 显示识别结果（默认 `⇧⌘R`，菜单 R） | 顶部右侧 508×537 悬浮结果面板，可拖动；无结果时菜单中不显示该入口 |
| 右键切换 OCR / 翻译服务 | Google、腾讯、百度、系统 Vision；Google 识别语言子菜单；Google/百度/OpenAI 翻译 |
| 连续识别、自动拼接 | 工具栏按钮，新结果以空行追加 |
| 原图预览 / 双栏校对 | 左侧 254pt 原图、右侧可编辑文本，可切换「显示原图」 |
| 识别后自动复制 | 自动写入剪贴板；工具栏复制按钮显示绿色「已复制」 |
| 自动隐藏（3 秒，悬停暂停） | 支持；开启「总在最前」时自动禁用 |
| 总在最前 / Pin | 结果面板层级切换为 floating |
| 状态菜单与右键服务菜单 | 左键菜单直接平铺截图、选择文件、识别结果、偏好设置、使用教程、退出；右键菜单以分隔线区分 OCR 与翻译服务 |
| 结果面板工具栏 | 翻译、复制、状态、连续识别、显示原图、自动隐藏、总在最前全部直达按钮，无折叠菜单 |
| 段落识别与排版优化 | 按行框聚类、按垂直间距分段；中文全角标点、中英文间距、去多余空格、英文句首大写 |
| 多 OCR 引擎 | 默认系统 Vision（离线），可选 Google OCR、腾讯 OCR、百度 OCR |
| 自动翻译（100+ 语言） | 结果面板 `⌘T`；Google 翻译（免密钥）、百度翻译、OpenAI 兼容接口；目标语言使用底部胶囊下拉选择 |
| 登录时启动 | `SMAppService.mainApp`；服务不可用时回退到用户 LaunchAgent |
| 截图提示音 | 通用设置开关，播放系统 `Grab.aiff` |
| 可修改快捷键 | 偏好设置「快捷键」页录制，Carbon 全局热键 |
| 偏好设置三页 | 自定义顶部页签「快捷键 / 账户 / 通用」，下拉控件右对齐，固定内边距与完整窗口底色 |

## 菜单与快捷键

左键状态菜单（菜单打开时单键生效）：

| 菜单项 | 键 |
| --- | --- |
| 截图识字 | C |
| 选择图片文件… | S |
| 识别结果（有结果后显示） | R |
| 偏好设置… | ⌘, |
| 使用教程… | |
| 退出 iText | ⌘Q |

右键状态菜单：

```text
OCR 服务
  Google OCR        G
  识别语言 >
  腾讯 OCR          T（配置 AppID/AppKey 后显示）
  百度 OCR          B
  ---
  系统 Vision（离线）
  ---
翻译服务
  Google 翻译
  百度翻译
  OpenAI（额外）
```

全局快捷键（可在偏好设置中修改）：

| 功能 | 默认快捷键 |
| --- | --- |
| 截图识字 | `⇧⌘1` |
| 选择图片文件 | `⇧⌘S` |
| 显示识别结果 | `⇧⌘R` |

结果面板为当前窗口时：`⌘T` 翻译、`⌘C` 复制全部（有选区时复制选区）、`⌘I` 显示/隐藏原图、`⌘H` 自动隐藏、`⌘P` 总在最前、`⌘W` / `Esc` 隐藏面板。工具栏右侧的「显示原图 / 自动隐藏 / 总在最前」按钮与快捷键等价。

## 界面截图

截图位于 `docs/screenshots/`，由测试离屏渲染生成：

- `result_single.png`：结果窗口双栏布局
- `result_translated.png`：原文 / 译文分栏与目标语言选择
- `result_text_only.png`：隐藏原图后的文本布局
- `preferences_shortcut.png` / `preferences_account.png` / `preferences_general.png`：偏好设置三页
- `selection_overlay.png`：截图选区遮罩
- `status_item.png`：菜单栏图标

## 开发与构建

```bash
cd MenuOCR
swift test                    # 76 个测试

# 首次构建：创建固定的本地代码签名证书（写入登录钥匙串，只需执行一次）
Scripts/create_signing_cert.sh

Scripts/build_app.sh          # 生成 ../dist/iText.app、iText.dmg、iText.zip（Universal 2）
```

- `build_app.sh` 默认使用证书 `iText Local Signing`；也可用 `CODESIGN_IDENTITY="证书名称" Scripts/build_app.sh` 指定已有证书。
- 脚本会验证签名后的 designated requirement 不是 `cdhash`，避免退回 ad-hoc 签名导致每次更新都丢失权限。
- 保存好登录钥匙串中的 `iText Local Signing` 私钥；后续发布必须使用同一证书签名，TCC 权限才能在更新后保留。

可选：设置 `MENUOCR_SNAPSHOT_DIR=../docs/screenshots` 运行 `swift test`，会刷新全部界面快照。

命令行自检（在仓库根目录执行）：

```bash
APP="dist/iText.app/Contents/MacOS/iText"

"$APP" --version
"$APP" --launch-status

# 系统 Vision（离线）
"$APP" --ocr MenuOCR/TestAssets/sample.png --translate zh-CN --json

# Google / 腾讯 / 百度 OCR（需要环境变量密钥）
GOOGLE_VISION_API_KEY=... "$APP" --ocr sample.png --engine google --json
TENCENT_OCR_APP_ID=... TENCENT_OCR_APP_KEY=... "$APP" --ocr sample.png --engine tencent --json
BAIDU_OCR_API_KEY=... BAIDU_OCR_SECRET_KEY=... "$APP" --ocr sample.png --engine baidu --json
```

源码结构：

- `Sources/MenuOCRLib/Models.swift`：设置、语言、快捷键模型
- `Sources/MenuOCRLib/TextPostProcessor.swift`：行/段落重建与排版清理
- `Sources/MenuOCRLib/OCRService.swift`：Vision / Google / 腾讯 / 百度 OCR
- `Sources/MenuOCRLib/TranslationService.swift`：Google / 百度 / OpenAI 翻译与分块
- `Sources/MenuOCRLib/ImageLoader.swift`：图片/PDF 加载与测试图片生成
- `Sources/MenuOCRLib/CaptureService.swift`：选区遮罩与系统截图
- `Sources/MenuOCRLib/HotKeyManager.swift`：Carbon 全局热键
- `Sources/MenuOCRLib/LaunchAtLogin.swift`：登录时启动与 LaunchAgent 回退
- `Sources/MenuOCRLib/AppController.swift`：菜单、状态栏、拖放、OCR/翻译流程
- `Sources/MenuOCRLib/ResultPanelController.swift`：结果面板 SwiftUI 视图
- `Sources/MenuOCRLib/PreferencesView.swift`：三页偏好设置与快捷键录制
- `Tests/MenuOCRLibTests/`：单元、UI 集成、真实 OCR/翻译测试
- `TestAssets/`：命令行自检示例图片与 PDF
- `Scripts/create_signing_cert.sh`：创建固定的本地代码签名证书
- `Scripts/build_app.sh`：Universal 2 构建、稳定签名、ZIP 与 DMG 打包

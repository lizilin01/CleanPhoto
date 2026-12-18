# CleanPhoto / 整理照片

iPhone 上一次看一张照片，决定留下还是放手。没有账号，没有自建后端，照片只在这台手机上处理；整理进度默认保存在本机，也可按需同步到自己的 iCloud 私有空间。

界面在 iOS 26+ 采用系统液态玻璃设计，iOS 17–25 自动回退为毛玻璃材质；竖屏交互，无任何第三方依赖，用 Xcode 打开即可运行。

---

## 新手快速上手（5 分钟跑起来）

### 环境要求

- macOS + **Xcode 27**（及以上，用于编译 iOS 26/27 液态玻璃 API）
- **iOS 17.0+**（模拟器或 iPhone 真机，仅竖屏；iOS 26+ 展示液态玻璃，iOS 17–25 自动适配毛玻璃材质）
- 无需 CocoaPods / SPM 第三方依赖

### 方式一：在 iOS 模拟器直接运行（推荐，零配置）

不需要 Apple 开发者账号或修改签名，开箱即跑：

```bash
git clone https://github.com/lizilin01/CleanPhoto.git
cd CleanPhoto
open PhotoSort.xcodeproj
```

1. 在 Xcode 顶部工具栏确认 Scheme 为 **`PhotoSort`**，设备选择任意 **iPhone 模拟器**（如 iPhone 17 / iPhone 18 Pro）。
2. 按 **`⌘R`** 编译运行。
3. 首次进入会有权限说明，点击「允许访问照片」并授权即可。
4. **添加测试照片**：模拟器默认只有几张系统示例图，直接把 Mac 上的照片/截图**拖拽到模拟器窗口里**，系统会自动导入到模拟器相册，马上就能体验卡片滑动、相似/模糊检测、截图找字等功能。

### 方式二：安装到自己的 iPhone 真机

如果要在真机上运行，因为工程默认配置了原作者的签名和 iCloud 容器，需要做以下 3 步修改：

1. **修改开发团队（Team）与 Bundle ID**：
   - 在 Xcode 左侧点击 `PhotoSort` 工程 → 依次选中 **`PhotoSort`** 和 **`PhotoSortWidget`** 两个 Target → 打开 **Signing & Capabilities**。
   - 将 **Team** 改为你自己的 Apple ID / 开发者团队。
   - 将 **Bundle Identifier** 改为你自己唯一的前缀，例如：
     - `PhotoSort`：`com.你的名字.cleanphoto`
     - `PhotoSortWidget`：`com.你的名字.cleanphoto.PhotoSortWidget`（必须与主 App 同前缀）
2. **关于免费 Apple ID（重要）**：
   - 免费个人账号（Personal Team）不支持 iCloud / CloudKit 能力。
   - 在 `PhotoSort` Target 的 **Signing & Capabilities** 里，点击 **iCloud** 卡片右上角的删除按钮将其移除，即可直接真机编译安装。
   - 移除 iCloud 不影响任何核心整理功能，进度默认保存在本机（SwiftData）。
   - 如果你有付费 Apple Developer 账号且需要体验 iCloud 同步，请在 iCloud 能力下新建自己的容器，并同步修改 `PhotoSort/Model/ICloudProgressSync.swift` 中的 `containerIdentifier`。
3. **运行与信任证书**：
   - 连接 iPhone，顶部选择你的真机，按 **`⌘R`** 安装。
   - 首次安装如提示未受信任的开发者，在 iPhone 上前往「设置 → 通用 → VPN 与设备管理」信任自己的开发者证书即可打开。

### 运行单元测试

在 Xcode 中直接按 **`⌘U`**，或在终端执行（将设备名替换为本机可用模拟器）：

```bash
xcodebuild test \
  -project PhotoSort.xcodeproj \
  -scheme PhotoSort \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

---

## 核心功能

**回顾**

- 随机抽出一组还没留下的照片，支持断点续看
- 照片盲盒：随机抽一张未留下的照片，留下、放手或换一张
- 往年今日，以及「回到那天」
- 本周翻过、留下、放手的统计数据
- 可调每组张数，以及放手之后多久不再抽到
- 配套桌面小组件（`PhotoSortWidget`），在桌面随机回顾照片

**清理**

- 按类别清理：截图、视频、相似、模糊
- 按相册整理：只回顾某个相册里的照片，按月份从新到旧
- 截图找字：本机 OCR 识别文字，结果缓存在这台设备上
- 相似和模糊用 Vision 在本机比对，只在点开时计算，不会自动删除

**记录**

- 查看看过、留下、放手的完整记录
- 已保留的照片支持多选取消保留（不会删除原图）
- 按拍摄年份生成的年度报告

## 手势操作

| 方向 | 结果 |
| --- | --- |
| 上滑 | 标记放手，卡片向上飞出 |
| 下滑 | 留下，计入已保留 |
| 左滑 | 下一张 |
| 右滑 | 上一张 |

底部按钮与手势一一对应。一组里标记放手的照片，看完后会再次汇总确认；系统删除弹窗确认后，照片才会进入系统相册的「最近删除」。

## 隐私说明

- 照片原图、缩略图、相似/模糊分析、截图文字识别全部在设备本地完成，永不上传
- 整理进度默认只写在本机（SwiftData），不主动联网
- 在「回顾设置」中手动开启「iCloud 同步」后，仅把脱敏后的整理进度（照片标识、操作与时间、断点、偏好，不含相册名称与截图文字）同步到用户自己的 iCloud 私有 CloudKit 空间，并可随时关闭或一键清除云端记录

## 目录结构

```text
.
├── PhotoSort.xcodeproj/         Xcode 工程与共享 Scheme
├── PhotoSort/
│   ├── PhotoSortApp.swift       应用入口
│   ├── Features/
│   │   ├── Design/              主题与液态玻璃样式
│   │   ├── Home/                回顾、清理、时间轴、相似/截图搜索
│   │   ├── Review/              卡片手势、全屏预览、盲盒、确认删除
│   │   ├── Kept/                记录、年度报告
│   │   └── Albums/              加入相册、按相册整理
│   ├── Model/                   抽组、SwiftData 记录、Vision 分析、OCR、iCloud 同步
│   └── Photos/                  PhotoKit、相册、按尺寸取图
├── PhotoSortWidget/             桌面随机回忆小组件
├── PhotoSortTests/              单元测试
└── PhotoSortUITests/            UI 测试
```

## 常见问题

- **Q：打开 Xcode 看到 Signing 红色报错怎么办？**
  - 如果只在**模拟器**上跑，直接选一台 iPhone 模拟器按 `⌘R` 即可，不会受签名影响。
  - 如果要装到**真机**，请按上方「方式二」修改 Team、Bundle ID，免费账号移除 iCloud 能力。
- **Q：模拟器里没有照片怎么测试？**
  - 直接把电脑里的图片文件拖进运行中的 iPhone 模拟器窗口，系统会自动保存到模拟器相册。

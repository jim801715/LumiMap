# LumiMap（拾光地图）iOS 项目

根据《LumiMap产品需求说明书.md》V1.0 实现的 iPhone 原生 App，Swift 5.9 + SwiftUI，最低支持 iOS 16。

> **只有 Windows 电脑、没有 Mac？** 直接用云端免费编译 + iPhone 自签安装，全程零成本。
> 见 **[Doc/iPhone真机试跑指南.md](Doc/iPhone真机试跑指南.md)**（GitHub Actions 编译 IPA → Sideloadly 签名 → 真机运行）。

## 功能实现对照

| 需求 | 实现文件 |
|------|----------|
| FR-01 相册授权与照片扫描 | `LumiMap/Services/PhotoLibraryService.swift` |
| FR-02 照片定位标记 | `LumiMap/Views/MapView.swift` |
| FR-03 时间轨迹绘制 | `LumiMap/ViewModels/MapViewModel.swift` 的 `trackSegments()` |
| FR-04 按年/月/时间段筛选 | `LumiMap/Models/TimeFilter.swift` + `Views/TimeFilterView.swift` |
| FR-05 城市聚合与照片展开 | `LumiMap/Services/ClusterService.swift` + `Views/CityPhotosView.swift` |
| FR-06 照片详情 | `LumiMap/Views/PhotoDetailView.swift` |
| FR-07 隐私与本地处理 | 全程只读相册元数据，不上传原图 |
| FR-10 离线底图下载与管理 | `LumiMap/Services/OfflineMapService.swift` + `Views/OfflineMapView.swift` |
| 地图合规（GCJ-02 转换） | `LumiMap/Services/CoordinateConverter.swift` |

## 一、环境要求

- macOS + Xcode 15 或以上
- CocoaPods 或 Swift Package Manager
- （可选）XcodeGen：`brew install xcodegen`

## 二、三步运行

### 1. 申请腾讯地图 Key（必须）

本项目使用**腾讯地图 iOS SDK**（符合国内地图合规要求，未使用 Google/Apple 地图）。

1. 打开腾讯位置服务开放平台：https://lbs.qq.com/dev/console/application/mine
2. 登录后创建应用，选择「iOS」平台，填写 Bundle ID：`com.lumimap.app`
3. 获取 Key 后，打开 `LumiMap/App/LumiMapApp.swift`，把占位符替换为你的 Key：

```swift
static let tencentMapKey = "你在腾讯位置服务申请的Key"
```

> ⚠️ **合规提醒**：不要把真实 Key 提交到 SVN 仓库。正式发布时建议：
> - 在腾讯开放平台配置 Key 的域名/应用签名白名单
> - 或将 Key 放到服务端代理，客户端不持有明文 Key
> - 本地开发可使用 `Secrets.swift`（已加入 .gitignore）管理

### 2. 生成 Xcode 项目

```bash
cd E:/SVN/SETSP/LumiMap
xcodegen generate
```

这会生成 `LumiMap.xcodeproj`。

### 3. 安装依赖并打开

```bash
pod install
open LumiMap.xcworkspace
```

在 Xcode 中选择 iPhone 模拟器或真机，Command+R 运行。

> 提示：如果 `pod install` 拉取失败，执行 `pod install --repo-update` 更新本地仓库。

## 三、主要功能说明

### 相册权限
首次打开会请求相册读取权限。App 只读取照片的 **GPS 坐标和拍摄时间**（PHAsset.location / creationDate），**不读取、不上传照片内容**。

### 照片地图
- 有 GPS 的照片会自动点亮在地图上
- 无 GPS 的照片（截图、微信转存、修图导出）不会显示，这是系统限制
- 地图点按城市聚合，点开可滑动查看该城市全部照片

### 时间筛选
顶部提供「全部 / 年份 / 月份 / 自定义时间段」四种筛选，地图与统计数字随筛选联动。

### 轨迹绘制
按拍摄时间顺序连接足迹点。相邻两张照片间隔超过 12 小时会断开，避免画出无意义的跨城直线。

### 离线地图（FR-10）
点击首页右上角的下载图标进入。首次进入会初始化离线数据，随后按"全国概要 / 省份（展开城市）/ 直辖市"列出可下载区域。

- 点「下载」开始，列表顶部显示进度，可随时取消；已下载的可「删除」，有过期的显示「更新」
- 下载后即使关闭网络，也能查看该区域的底图 + 本地足迹点
- 省份节点本身不可下载（SDK 限制），需展开下载具体城市
- 只缓存地图影像；照片、坐标、轨迹始终在本机，不上传
- 依赖 SDK 4.3.5+，当前 Podfile 的 `QMapKit ~> 4.5` 已满足

## 四、当前版本未实现（对应需求文档 P1/P2）

- FR-08 手动补位置（P1）
- FR-09 AI 推测无 GPS 照片位置（P2，涉及隐私权衡待确认）
- 轨迹播放动画、分享海报（P1）

## 五、已知注意事项

1. **QMapKit 是 Objective-C SDK**，通过 `LumiMap-Bridging-Header.h` 桥接。若 delegate 方法签名与你集成的 SDK 版本不一致，Xcode 会给出提示，按提示微调即可。
2. **CLGeocoder 频率限制**：城市反查做了串行 + 0.1 秒间隔 + 内存缓存。照片很多时首次加载会稍慢。
3. **坐标系**：照片 GPS 是 WGS-84，已通过 `CoordinateConverter.swift` 转为 GCJ-02，符合国内地图合规要求。
4. **境外照片**：境外坐标不做转换，直接显示。
5. **离线地图枚举**：`OfflineMapService` 用 `rawValue` 映射 SDK 的 `QOfflineItemStatus` / `QOfflineItemDownloadStatus`，避免 OC 枚举导入 Swift 后的命名差异。若你集成的 SDK 版本枚举数值有变，以头文件为准调整原始值。

## 六、授权与合规（上架前必读）

- **个人非商业使用**：腾讯位置服务的 iOS 地图 SDK（含离线地图）免费，个人开发者注册 Key 即可用。
- **企业/商业用途**：必须办理腾讯位置服务商业授权（第三方统计约 5 万元/年起，以官方商务报价为准）。未办理会被停止服务调用。离线地图是 SDK 自带能力，**不改变授权要求**。
- **App Store 上架**：若 App 收费、含广告或由公司主体运营，请按商业用途处理，先咨询腾讯商务。
- **隐私政策**：必须声明使用了腾讯位置服务；用户同意隐私政策前不得初始化 SDK。这是监管与平台的明确要求。
- **配额**：你的场景（本地读 EXIF + 系统 CLGeocoder + 地图打点）对 WebService API 依赖极低，个人免费额度足够；额度规则见 https://lbs.qq.com/quotaImprove （2025.11.13 版）。

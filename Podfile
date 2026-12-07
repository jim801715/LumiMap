platform :ios, '16.0'

# 腾讯地图 SDK 从 2026-12 起在 CocoaPods 主仓转只读，
# 新版本发布在腾讯自己的 Specs 源，两个源都保留以兼容各版本。
source 'https://github.com/CocoaPods/Specs.git'
source 'https://github.com/TencentLBS/Specs.git'

target 'LumiMap' do
  # 腾讯地图 iOS 2D 地图 SDK（QMapKit 是它的子模块名，不是 pod 名）
  # 使用 4.5.x：默认包含 QMapKit / QMapFoundation 等全部子模块，
  # 与 LumiMap-Bridging-Header.h 中的 #import <QMapKit/QMapKit.h> 对应。
  # 4.5.6+ 起地图 SDK 依赖 QMapFoundation，模拟器/真机均可编译。
  pod 'Tencent-MapSDK', '~> 4.5'
  # 4.5.6 起地图 SDK 依赖基础库 QMapFoundationKit.framework，
  # 它不在 Tencent-MapSDK 的子模块里，而是独立的 Tencent-MapFoundation pod。
  # 不引入会导致链接期报 QBaseReportEvent / QFoundationPrivacy 等 undefined symbol。
  pod 'Tencent-MapFoundation', '~> 5.2'
end

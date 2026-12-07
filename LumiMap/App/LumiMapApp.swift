//
//  LumiMapApp.swift
//  LumiMap
//
//  App 入口，配置腾讯地图 SDK Key
//

import SwiftUI
import QMapKit   // QMapServices（Key 配置类）在此模块中

@main
struct LumiMapApp: App {
    init() {
        // 腾讯地图 SDK Key 配置
        // 【重要】请将下方占位符替换为你在腾讯位置服务开放平台申请的 Key
        // 申请地址：https://lbs.qq.com/dev/console/application/mine
        // 合规要求：Key 不得硬编码明文提交到代码仓库，正式发布建议走服务端代理或配置白名单
        // 4.x SDK：单例方法为 sharedServices()，属性为 APIKey（Swift 导入后为 apiKey）
        QMapServices.sharedServices().apiKey = MapConfiguration.tencentMapKey
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

/// 地图相关配置集中管理
enum MapConfiguration {
    /// 腾讯地图 Key 占位符
    /// - 本地开发：直接把下方字符串替换为你的 Key（注意不要提交到仓库）
    /// - CI 编译：在 GitHub Actions 里配置 Secrets → TENCENT_MAP_KEY，
    ///   工作流会自动注入，无需改动本文件
    /// - 未配置 Key 时 App 仍可启动，但地图底图会鉴权失败（界面与照片墙可正常验证）
    /// 申请地址：https://lbs.qq.com/dev/console/application/mine
    /// 注意：请勿将真实 Key 明文提交到 SVN/Git 仓库
    static let tencentMapKey = "请在腾讯位置服务开放平台申请Key并替换此占位符"
}

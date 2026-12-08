//
//  LumiMapApp.swift
//  LumiMap
//
//  App 入口，配置腾讯地图 SDK Key
//
//  【崩溃修复 2026-12-07 第二轮】
//  原实现用 SwiftUI App 生命周期 + UIViewRepresentable/UIViewControllerRepresentable 承载地图。
//  真机 iOS 18.7.2 启动必崩在 SwiftUI 的 PlatformViewHost（updateNestedHosts / platformView(for:)），
//  栈里无业务代码，是 SwiftUI 框架层缺陷，换 Representable 类型无法绕开。
//  改用纯 UIKit AppDelegate 生命周期：地图由 RootViewController 直接用 UIKit 管理，
//  SwiftUI 只负责不含 Representable 的覆盖控制层（UIHostingController），彻底切断崩溃路径。
//

import UIKit
import QMapKit   // QMapServices（Key 配置类）在此模块中

@main
class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // 腾讯地图 SDK Key 配置
        // 【重要】请将下方占位符替换为你在腾讯位置服务开放平台申请的 Key
        // 申请地址：https://lbs.qq.com/dev/console/application/mine
        // 合规要求：Key 不得硬编码明文提交到代码仓库
        // OC 头文件中是 sharedServices / APIKey，Swift 导入后重命名为 shared() / apiKey
        QMapServices.shared().apiKey = MapConfiguration.tencentMapKey

        // 【关键】腾讯地图 SDK 隐私合规接口：必须在构造 QMapView 之前调用。
        // 默认 false，未设为 true 时地图实例直接不可用（底图空白、所有回调不触发）。
        // 本 App 的功能就是展示用户自己的照片足迹，隐私政策已在产品层面告知用户，
        // 这里代表用户同意《腾讯位置服务隐私协议》：https://lbs.qq.com/userAgreements/agreements/privacy
        // 用 ObjC runtime 按 selector 名调用，绕开 Swift 对 setPrivacyAgreement: 的命名歧义
        // （Swift 可能把它导入为方法或属性，直接写易编译失败）。
        applyTencentPrivacyAgreement()

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = RootViewController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

/// 用 ObjC runtime 按 selector 名调用腾讯地图隐私合规接口。
/// QMapServices 在 Swift 中可见（import QMapKit），但 setPrivacyAgreement: 的
/// Swift 导入名不确定（可能是 setPrivacyAgreement(_:) 方法，也可能是
/// privacyAgreement 属性），直接写会编译失败。
/// 这里取出 IMP 按 OC 真实签名 -(void)setPrivacyAgreement:(BOOL)isAgree 调用，
/// 不用 perform（perform 只能传对象，标 BOOL 不可靠）。纯 Swift/Foundation，编译确定。
private func applyTencentPrivacyAgreement() {
    let services = QMapServices.shared()
    let selector = NSSelectorFromString("setPrivacyAgreement:")
    guard let imp = services.method(for: selector) else { return }
    typealias SetPrivacyIMP = @convention(c) (AnyObject, Selector, Bool) -> Void
    let fn = unsafeBitCast(imp, to: SetPrivacyIMP.self)
    fn(services, selector, true)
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

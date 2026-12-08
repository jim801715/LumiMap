//
//  LumiMap-Bridging-Header.h
//  LumiMap
//
//  Swift 项目桥接腾讯地图 Objective-C SDK
//

#ifndef LumiMap_Bridging_Header_h
#define LumiMap_Bridging_Header_h

#import <QMapKit/QMapKit.h>
#import <QMapFoundationKit/QMapFoundationKit.h>

// 隐私合规接口必须在构造 QMapView 之前调用。
// 用 ObjC 内联函数包装，避免 Swift 对 setPrivacyAgreement: Selector 的命名歧义。
static inline void LumiMapApplyPrivacyAgreement(void) {
    [[QMapServices sharedServices] setPrivacyAgreement:YES];
}

#endif /* LumiMap_Bridging_Header_h */

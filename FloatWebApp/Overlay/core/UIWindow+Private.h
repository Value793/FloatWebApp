//
//  UIWindow+Private.h
//  UIWindow 私有 contextId，供 SBSAccessibilityWindowHostingController 注册使用。
//

#import <UIKit/UIKit.h>

@interface UIWindow (Private)
- (unsigned)_contextId;
@end

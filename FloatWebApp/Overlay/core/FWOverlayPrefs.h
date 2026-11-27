#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const FWOverlayPrefsURL;
extern NSString *const FWOverlayPrefsWidth;
extern NSString *const FWOverlayPrefsHeight;
extern NSString *const FWOverlayPrefsOriginX;
extern NSString *const FWOverlayPrefsOriginY;

/// The mobile app passes this absolute path to its root overlay process.
NSString *FWOverlayConfigPath(void);
void FWSetOverlayConfigPath(NSString *path);
BOOL FWPublishOverlaySettings(NSString *url, double width, double height);

@interface FWOverlayPrefs : NSObject
@property (nonatomic, copy, nullable) NSString *urlString;
@property (nonatomic) CGFloat width;
@property (nonatomic) CGFloat height;
@property (nonatomic) CGFloat originX;
@property (nonatomic) CGFloat originY;
+ (instancetype)loadFromStandardDefaults;
- (nullable NSURL *)resolvedURL;
- (BOOL)saveFrame:(CGRect)frame;
@end

NS_ASSUME_NONNULL_END

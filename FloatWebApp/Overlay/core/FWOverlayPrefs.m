#import "FWOverlayPrefs.h"
#import <unistd.h>
#import <math.h>

NSString *const FWOverlayPrefsURL = @"floatUrl";
NSString *const FWOverlayPrefsWidth = @"floatWidth";
NSString *const FWOverlayPrefsHeight = @"floatHeight";
NSString *const FWOverlayPrefsOriginX = @"floatOriginX";
NSString *const FWOverlayPrefsOriginY = @"floatOriginY";
static NSString *gConfigPath;

NSString *FWOverlayConfigPath(void)
{
    if (!gConfigPath) {
        NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                                NSUserDomainMask, YES).firstObject;
        gConfigPath = [[support stringByAppendingPathComponent:@"FloatWeb"]
                       stringByAppendingPathComponent:@"overlay.plist"];
    }
    return gConfigPath;
}

void FWSetOverlayConfigPath(NSString *path) { gConfigPath = [path copy]; }

static NSMutableDictionary *FWReadConfig(void)
{
    return [[NSDictionary dictionaryWithContentsOfFile:FWOverlayConfigPath()] mutableCopy]
           ?: [NSMutableDictionary dictionary];
}

static BOOL FWWriteConfig(NSDictionary *values)
{
    NSString *path = FWOverlayConfigPath();
    NSFileManager *files = NSFileManager.defaultManager;
    NSDictionary *oldAttributes = [files attributesOfItemAtPath:path error:nil];
    if (![files createDirectoryAtPath:path.stringByDeletingLastPathComponent
          withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    if (![values writeToFile:path atomically:YES]) return NO;

    NSMutableDictionary *attributes = [@{NSFilePosixPermissions: @0600,
                                         NSFileProtectionKey: NSFileProtectionNone} mutableCopy];
    // Atomic root writes must leave the configuration readable by the mobile UI.
    if (geteuid() == 0 && oldAttributes[NSFileOwnerAccountID]) {
        attributes[NSFileOwnerAccountID] = oldAttributes[NSFileOwnerAccountID];
        attributes[NSFileGroupOwnerAccountID] = oldAttributes[NSFileGroupOwnerAccountID];
    }
    return [files setAttributes:attributes ofItemAtPath:path error:nil];
}

BOOL FWPublishOverlaySettings(NSString *url, double width, double height)
{
    NSMutableDictionary *values = FWReadConfig();
    values[FWOverlayPrefsURL] = url;
    values[FWOverlayPrefsWidth] = @(width);
    values[FWOverlayPrefsHeight] = @(height);
    if (!values[FWOverlayPrefsOriginX]) values[FWOverlayPrefsOriginX] = @24;
    if (!values[FWOverlayPrefsOriginY]) values[FWOverlayPrefsOriginY] = @100;
    return FWWriteConfig(values);
}

static CGFloat FWClamp(CGFloat value, CGFloat low, CGFloat high)
{
    if (!isfinite(value)) value = low;
    return MIN(MAX(value, low), MAX(low, high));
}

@implementation FWOverlayPrefs
+ (instancetype)loadFromStandardDefaults
{
    // Use the explicit shared file, not root's NSUserDefaults domain.
    NSDictionary *values = FWReadConfig();
    FWOverlayPrefs *prefs = [FWOverlayPrefs new];
    prefs.urlString = values[FWOverlayPrefsURL];
    CGRect screen = UIScreen.mainScreen.bounds;
    CGFloat width = [values[FWOverlayPrefsWidth] doubleValue];
    CGFloat height = [values[FWOverlayPrefsHeight] doubleValue];
    prefs.width = FWClamp(width > 0 ? width : 300, 150, CGRectGetWidth(screen));
    prefs.height = FWClamp(height > 0 ? height : 450, 180, CGRectGetHeight(screen));
    prefs.originX = FWClamp([values[FWOverlayPrefsOriginX] doubleValue], 0,
                            CGRectGetWidth(screen) - prefs.width);
    prefs.originY = FWClamp([values[FWOverlayPrefsOriginY] doubleValue], 0,
                            CGRectGetHeight(screen) - prefs.height);
    return prefs;
}

- (NSURL *)resolvedURL
{
    NSString *text = [self.urlString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return nil;
    if (![text containsString:@"://"]) text = [@"https://" stringByAppendingString:text];
    NSURL *url = [NSURL URLWithString:text];
    if (!url.host.length || ![@[@"http", @"https"] containsObject:url.scheme.lowercaseString]) return nil;
    return url;
}

- (BOOL)saveFrame:(CGRect)frame
{
    NSMutableDictionary *values = FWReadConfig();
    values[FWOverlayPrefsWidth] = @(frame.size.width);
    values[FWOverlayPrefsHeight] = @(frame.size.height);
    values[FWOverlayPrefsOriginX] = @(frame.origin.x);
    values[FWOverlayPrefsOriginY] = @(frame.origin.y);
    return FWWriteConfig(values);
}
@end

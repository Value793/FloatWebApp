// Independent overlay bootstrap, adapted from Lessica/TrollSpeed (MIT).
#import <UIKit/UIKit.h>
#import <notify.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <unistd.h>
#import <signal.h>
#import <errno.h>
#import <sys/stat.h>
#import <stdlib.h>
#import <string.h>
#import "IOKit+SPI.h"
#import "AXEventRepresentation.h"
#import "UIApplication+Private.h"
#import "FWOverlayPrefs.h"
#import "TSEventFetcher.h"

static const char *FWPIDPath = "/var/mobile/Library/Caches/com.yg.floatweb.overlay.pid";
static BOOL gOwnPIDFile;

static void FWCleanupPID(void) { if (gOwnPIDFile) unlink(FWPIDPath); }

static void FWWriteError(NSString *message)
{
    NSString *path = [FWOverlayConfigPath() stringByAppendingString:@".error"];
    [message writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    chmod(path.fileSystemRepresentation, 0644);
}

static pid_t FWReadPID(void)
{
    NSString *path = [NSString stringWithUTF8String:FWPIDPath];
    return (pid_t)[[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] intValue];
}

static BOOL FWPIDIsAlive(pid_t pid)
{
    return pid > 1 && (kill(pid, 0) == 0 || errno == EPERM);
}

static void FWOverlayEventCallback(void *target, void *refcon,
                                    IOHIDServiceRef service, IOHIDEventRef event)
{
    Class representationClass = objc_getClass("AXEventRepresentation");
    if (!representationClass) return;
    AXEventRepresentation *representation = [representationClass representationWithHIDEvent:event
                                                    hidStreamIdentifier:@"UIApplicationEvents"];
    if (!representation) return;
    dispatch_async(dispatch_get_main_queue(), ^{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        UIWindow *window = UIApplication.sharedApplication.windows.firstObject;
#pragma clang diagnostic pop
        if (!window) return;
        CGPoint point = [window convertPoint:representation.location fromWindow:nil];
        UIView *view = [window hitTest:point withEvent:nil];
        UITouchPhase phase;
        if (representation.isTouchDown) phase = UITouchPhaseBegan;
        else if (representation.isMove) phase = UITouchPhaseMoved;
        else if (representation.isCancel) phase = UITouchPhaseCancelled;
        else if (representation.isLift || representation.isInRangeLift) phase = UITouchPhaseEnded;
        else return;
        NSInteger identity = [representation.handInfo.paths.firstObject pathIdentity];
        if (identity <= 0) return;
        [TSEventFetcher receiveAXEventID:identity atGlobalCoordinate:point
                          withTouchPhase:phase inWindow:window onView:view];
    });
}

static int FWRunOverlay(void)
{
    if (FWPIDIsAlive(FWReadPID())) { notify_post("com.yg.floatweb.reload"); return 0; }
    // Resolve private APIs at runtime so the public Xcode SDK can build the app.
    void *backboard = dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_NOW | RTLD_GLOBAL);
    void *graphics = dlopen("/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices", RTLD_NOW | RTLD_GLOBAL);
    dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_NOW | RTLD_GLOBAL);
    dlopen("/System/Library/PrivateFrameworks/AccessibilityUtilities.framework/AccessibilityUtilities", RTLD_NOW | RTLD_GLOBAL);

    void (*initializeGraphics)(void) = graphics ? dlsym(graphics, "GSInitialize") : NULL;
    void (*startDisplayServices)(void) = backboard ? dlsym(backboard, "BKSDisplayServicesStart") : NULL;
    void (*initializeApplication)(void) = dlsym(RTLD_DEFAULT, "UIApplicationInitialize");
    void (*instantiateApplication)(id) = dlsym(RTLD_DEFAULT, "UIApplicationInstantiateSingleton");
    void *(*registerHID)(void (*)(void *, void *, IOHIDServiceRef, IOHIDEventRef)) =
        backboard ? dlsym(backboard, "BKSHIDEventRegisterEventCallback") : NULL;
    void (*initializeEvents)(Boolean) = graphics ? dlsym(graphics, "GSEventInitialize") : NULL;
    void (*pushRunLoopMode)(CFStringRef) = graphics ? dlsym(graphics, "GSEventPushRunLoopMode") : NULL;

    if (!initializeGraphics || !startDisplayServices || !initializeApplication ||
        !instantiateApplication || !registerHID || !initializeEvents || !pushRunLoopMode ||
        !objc_getClass("AXEventRepresentation") || !objc_getClass("SBSAccessibilityWindowHostingController")) {
        FWWriteError(@"系统浮窗接口缺失；此安装包面向 iOS 16.1.1 + TrollStore，其他版本需实机适配");
        return 1;
    }
    [UIScreen class];
    CFRunLoopGetCurrent();
    initializeGraphics();
    startDisplayServices();
    initializeApplication();
    instantiateApplication(objc_getClass("FWOverlayApplication"));
    static id<UIApplicationDelegate> overlayDelegate;
    overlayDelegate = [[objc_getClass("FWOverlayAppDelegate") alloc] init];
    UIApplication.sharedApplication.delegate = overlayDelegate;
    [UIApplication.sharedApplication _accessibilityInit];
    [NSRunLoop currentRunLoop];
    registerHID(FWOverlayEventCallback);
    initializeEvents(false);
    pushRunLoopMode(kCFRunLoopDefaultMode);
    [UIApplication.sharedApplication __completeAndRunAsPlugin];

    NSString *pid = [NSString stringWithFormat:@"%d", getpid()];
    NSString *pidFile = [NSString stringWithUTF8String:FWPIDPath];
    if (![pid writeToFile:pidFile atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
        FWWriteError(@"浮窗已创建，但进程状态文件写入失败");
        return 1;
    }
    chmod(FWPIDPath, 0644);
    gOwnPIDFile = YES;
    atexit(FWCleanupPID);
    int springboardToken;
    notify_register_dispatch("SBSpringBoardDidLaunchNotification", &springboardToken,
                              dispatch_get_main_queue(), ^(int token) {
        notify_cancel(token);
        exit(0); // Reopen from the main app after a SpringBoard restart.
    });
    CFRunLoopRun();
    return 0;
}

int main(int argc, char *argv[])
{
    // UIKit/XCTest may pass their own arguments during an ordinary app launch.
    // Interpret configuration/HOME only for our explicit helper commands.
    BOOL helperMode = argc > 1 &&
        (strcmp(argv[1], "-overlay") == 0 || strcmp(argv[1], "-check") == 0 ||
         strcmp(argv[1], "-exit") == 0);
    // Keep WebKit storage in the installing user's data container, even as root.
    if (helperMode && argc > 3) {
        setenv("HOME", argv[3], 1);
        setenv("CFFIXED_USER_HOME", argv[3], 1);
    }
    @autoreleasepool {
        if (!helperMode) return UIApplicationMain(argc, argv, nil, @"FWAppDelegate");
        if (argc > 2) FWSetOverlayConfigPath([NSString stringWithUTF8String:argv[2]]);
        @try {
            if (strcmp(argv[1], "-overlay") == 0) return FWRunOverlay();
            if (strcmp(argv[1], "-check") == 0) return FWPIDIsAlive(FWReadPID()) ? 1 : 0;
            if (strcmp(argv[1], "-exit") == 0) {
                pid_t pid = FWReadPID();
                if (pid > 1 && kill(pid, SIGTERM) != 0 && errno != ESRCH) {
                    FWWriteError([NSString stringWithFormat:@"停止浮窗失败：%s", strerror(errno)]);
                    return 1;
                }
                unlink(FWPIDPath);
                return 0;
            }
        } @catch (NSException *exception) {
            FWWriteError([NSString stringWithFormat:@"浮窗启动异常：%@", exception.reason ?: exception.name]);
            return 1;
        }
        return UIApplicationMain(argc, argv, nil, @"FWAppDelegate");
    }
}

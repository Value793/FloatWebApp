#import "FWOverlayApplication.h"
#import "UIApplication+Private.h"
#import "UIEventDispatcher.h"
#import "UIEventFetcher.h"
#import "pac_helper.h"
#import <objc/runtime.h>
#import <notify.h>

@implementation FWOverlayApplication
- (instancetype)init
{
    if ((self = [super init])) {
        int token;
        notify_register_dispatch("com.yg.floatweb.dismiss", &token, dispatch_get_main_queue(), ^(int current) {
            notify_cancel(current);
            [UIView animateWithDuration:0.15 animations:^{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
                self.windows.firstObject.alpha = 0;
#pragma clang diagnostic pop
            } completion:^(BOOL finished) { [self terminateWithSuccess]; }];
        });
        [self prepareEventRunLoopSources];
    }
    return self;
}

- (void)prepareEventRunLoopSources
{
    UIEventDispatcher *dispatcher = [self valueForKey:@"eventDispatcher"];
    if (!dispatcher) {
        @throw [NSException exceptionWithName:@"FloatWebEventError" reason:@"系统事件调度器缺失" userInfo:nil];
    }
    if ([dispatcher respondsToSelector:@selector(_installEventRunLoopSources:)]) {
        [dispatcher _installEventRunLoopSources:CFRunLoopGetMain()];
    } else {
        // Some iOS versions omit the ObjC selector; TrollSpeed's bounded arm64
        // lookup locates the same internal installer without changing its code.
        void (*install)(id, SEL, CFRunLoopRef) = NULL;
#if defined(__arm64__)
        IMP implementation = class_getMethodImplementation(UIApplication.class, @selector(_run));
        const uint32_t *instructions = (const uint32_t *)make_sym_readable((void *)implementation);
        for (int index = 0; instructions && index < 0x13d; index++) {
            if (instructions[index] != 0xaa0003e2 || (instructions[index + 1] & 0xff000000) != 0xaa000000) continue;
            uint32_t branch = instructions[index + 2];
            if ((branch & 0xfc000000) != 0x94000000) continue;
            int64_t offset = branch & 0x03ffffff;
            if (offset & 0x02000000) offset -= 0x04000000;
            const uint32_t *destination = (const uint32_t *)((uintptr_t)&instructions[index + 2] + offset * 4);
            if ((*destination & 0xff000000) != 0xb4000000) continue;
            install = (void (*)(id, SEL, CFRunLoopRef))make_sym_callable((void *)destination);
            break;
        }
#endif
        if (!install) {
            @throw [NSException exceptionWithName:@"FloatWebEventError" reason:@"当前 iOS 的触摸事件源尚未适配" userInfo:nil];
        }
        install(dispatcher, @selector(_installEventRunLoopSources:), CFRunLoopGetMain());
    }
    UIEventFetcher *fetcher = [[objc_getClass("UIEventFetcher") alloc] init];
    if (!fetcher) {
        @throw [NSException exceptionWithName:@"FloatWebEventError" reason:@"系统事件接收器缺失" userInfo:nil];
    }
    [dispatcher setValue:fetcher forKey:@"eventFetcher"];
    if ([fetcher respondsToSelector:@selector(setEventFetcherSink:)]) [fetcher setEventFetcherSink:dispatcher];
    else [fetcher setValue:dispatcher forKey:@"eventFetcherSink"];
    [self setValue:fetcher forKey:@"eventFetcher"];
}
@end

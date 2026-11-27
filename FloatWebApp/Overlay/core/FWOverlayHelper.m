#import "FWOverlayHelper.h"
#import "FWOverlayPrefs.h"
#import <spawn.h>
#import <notify.h>
#import <sys/wait.h>
#import <sys/stat.h>
#import <unistd.h>
#import <signal.h>
#import <errno.h>
#import <string.h>
#import <dlfcn.h>

extern char **environ;
static NSString *gLastError;
static NSString *const FWPIDPath = @"/var/mobile/Library/Caches/com.yg.floatweb.overlay.pid";

static pid_t FWReadPID(void)
{
    NSString *text = [NSString stringWithContentsOfFile:FWPIDPath
                                               encoding:NSUTF8StringEncoding error:nil];
    return (pid_t)text.intValue;
}

BOOL FWOverlayIsRunning(void)
{
    pid_t pid = FWReadPID();
    return pid > 1 && (kill(pid, 0) == 0 || errno == EPERM);
}

static pid_t FWSpawnChild(NSString *argument)
{
    typedef int (*PersonaFn)(const posix_spawnattr_t *, uid_t, uint32_t);
    typedef int (*IdentityFn)(const posix_spawnattr_t *, uid_t);
    PersonaFn setPersona = (PersonaFn)dlsym(RTLD_DEFAULT, "posix_spawnattr_set_persona_np");
    IdentityFn setUID = (IdentityFn)dlsym(RTLD_DEFAULT, "posix_spawnattr_set_persona_uid_np");
    IdentityFn setGID = (IdentityFn)dlsym(RTLD_DEFAULT, "posix_spawnattr_set_persona_gid_np");
    if (!setPersona || !setUID || !setGID) {
        gLastError = @"当前系统缺少巨魔浮窗启动接口";
        return -1;
    }
    posix_spawnattr_t attributes;
    int result = posix_spawnattr_init(&attributes);
    if (result) {
        gLastError = [NSString stringWithFormat:@"初始化启动参数失败：%d", result];
        return -1;
    }
    result = setPersona(&attributes, 99, 1);
    if (!result) result = setUID(&attributes, 0);
    if (!result) result = setGID(&attributes, 0);
    if (result) {
        posix_spawnattr_destroy(&attributes);
        gLastError = [NSString stringWithFormat:@"设置巨魔进程身份失败：%d", result];
        return -1;
    }
    NSString *executable = NSBundle.mainBundle.executablePath;
    NSString *config = FWOverlayConfigPath();
    NSString *home = NSHomeDirectory();
    const char *arguments[] = {executable.fileSystemRepresentation, argument.UTF8String,
                               config.fileSystemRepresentation, home.fileSystemRepresentation, NULL};
    pid_t pid = -1;
    result = posix_spawn(&pid, executable.fileSystemRepresentation, NULL, &attributes,
                         (char *const *)arguments, environ);
    posix_spawnattr_destroy(&attributes);
    if (result) {
        gLastError = [NSString stringWithFormat:@"启动失败：%s（%d），请用 TrollStore 安装巨魔版", strerror(result), result];
        return -1;
    }
    gLastError = nil;
    return pid;
}

static void FWReapChild(pid_t pid)
{
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        int status;
        while (waitpid(pid, &status, 0) == -1 && errno == EINTR) {}
    });
}

BOOL FWStartOverlay(void)
{
    if (FWOverlayIsRunning()) {
        FWReloadOverlay();
        return YES;
    }
    // Remove a previous launch's error before requesting another process.
    [NSFileManager.defaultManager removeItemAtPath:[FWOverlayConfigPath() stringByAppendingString:@".error"] error:nil];
    pid_t pid = FWSpawnChild(@"-overlay");
    if (pid <= 0) return NO;
    FWReapChild(pid);
    return YES;
}

BOOL FWStopOverlay(void)
{
    if (!FWOverlayIsRunning()) return YES;
    pid_t pid = FWSpawnChild(@"-exit");
    if (pid <= 0) return NO;
    FWReapChild(pid);
    return YES;
}

void FWReloadOverlay(void) { notify_post("com.yg.floatweb.reload"); }
void FWDismissOverlay(void) { notify_post("com.yg.floatweb.dismiss"); }
NSString *FWOverlayLastError(void)
{
    NSString *error = [NSString stringWithContentsOfFile:[FWOverlayConfigPath() stringByAppendingString:@".error"]
                                               encoding:NSUTF8StringEncoding error:nil];
    return error.length ? error : gLastError;
}

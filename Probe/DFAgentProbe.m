//
//  DFAgentProbe.m
//  DF 探针 v0.1
//  目的只有一个：在你那台越狱机上证明三件事，别猜。
//    1) 注入真的生效（这个面板能出现在 SpringBoard 上）
//    2) 能抓屏（私有 _UICreateScreenUIImage，失败退回窗口快照）
//    3) 能注入点击（三套坐标/参数变体依次试，报告哪套成功）
//  不依赖任何私有头文件，IOKit 私有符号全部运行时 dlsym 取。
//

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Foundation/Foundation.h>
#import <mach/mach_time.h>
#import <dlfcn.h>
#import <stdarg.h>
#import <stdbool.h>
#import <sys/utsname.h>
#import <unistd.h>

// ---------------- IOHID 私有 API（运行时符号） ----------------

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;

typedef IOHIDEventRef (*DFCreateFingerFn)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t,
                                          double, double, double, double, double, bool, bool, uint32_t);
typedef IOHIDEventSystemClientRef (*DFClientCreateFn)(CFAllocatorRef);
typedef void (*DFDispatchFn)(IOHIDEventSystemClientRef, IOHIDEventRef);
typedef void (*DFSetIntFn)(IOHIDEventRef, uint32_t, int64_t);

static DFCreateFingerFn pCreateFinger = NULL;
static DFClientCreateFn pClientCreate = NULL;
static DFDispatchFn pDispatch = NULL;
static DFSetIntFn pSetInt = NULL;

static const uint32_t DFMaskRangeTouch = 0x1 | 0x2;   // Range | Touch

// ---------------- 全局 ----------------

static UIWindow *gWindow = nil;
static NSMutableString *gLog = nil;
static UITextView *gLogView = nil;
static UIImageView *gThumb = nil;
static UILabel *gResult = nil;
static UILabel *gInfo = nil;
static UIButton *gTapButton = nil;
static int gTapCount = 0;
static NSString *gDir = @"/var/mobile/Library/DFRA";

static NSString *DFLogPath(void) {
    return [gDir stringByAppendingPathComponent:@"probe.log"];
}

static void DFLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);

    NSLog(@"[DFProbe] %@", s);

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:gDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], s];
    NSData *d = [line dataUsingEncoding:NSUTF8StringEncoding];
    if ([fm fileExistsAtPath:DFLogPath()]) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:DFLogPath()];
        if (fh) {
            @try { [fh seekToEndOfFile]; [fh writeData:d]; [fh closeFile]; }
            @catch (NSException *e) { }
        }
    } else {
        [d writeToFile:DFLogPath() atomically:NO];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (!gLog) gLog = [NSMutableString string];
        [gLog appendString:s];
        [gLog appendString:@"\n"];
        if (gLogView) {
            gLogView.text = gLog;
            [gLogView scrollRangeToVisible:NSMakeRange(gLogView.text.length, 0)];
        }
    });
}

// ---------------- 环境自检 ----------------

static NSString *DFMachine(void) {
    struct utsname u;
    uname(&u);
    return [NSString stringWithUTF8String:u.machine];
}

static void DFCheckEnvironment(void) {
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    NSString *ver = info[@"CFBundleShortVersionString"] ?: @"?";
    NSString *build = info[@"CFBundleVersion"] ?: @"?";
    NSString *name = info[@"CFBundleExecutable"] ?: @"?";
    BOOL jb = [[NSFileManager defaultManager] fileExistsAtPath:@"/var/jb"];
    CGRect b = [UIScreen mainScreen].bounds;
    CGFloat sc = [UIScreen mainScreen].scale;

    DFLog(@"注入生效：本进程 %@ · pid %d", name, getpid());
    DFLog(@"系统 %@ (%@) · 机型 %@", ver, build, DFMachine());
    DFLog(@"越狱形态：%@", jb ? @"rootless（有 /var/jb）" : @"rootful 或无 /var/jb");
    DFLog(@"屏幕 %.0fx%.0f @%.0fx", b.size.width, b.size.height, sc);

    if (gInfo) {
        gInfo.text = [NSString stringWithFormat:@"%@ · iOS %@（%@）\n%@ · 屏幕 %.0fx%.0f",
                      DFMachine(), ver, build,
                      jb ? @"rootless" : @"无 /var/jb",
                      b.size.width * sc, b.size.height * sc];
    }

    void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
    if (!io) io = dlopen("/System/Library/PrivateFrameworks/IOKit.framework/IOKit", RTLD_LAZY);
    if (io) {
        pCreateFinger = (DFCreateFingerFn)dlsym(io, "IOHIDEventCreateDigitizerFingerEvent");
        pClientCreate = (DFClientCreateFn)dlsym(io, "IOHIDEventSystemClientCreate");
        pDispatch = (DFDispatchFn)dlsym(io, "IOHIDEventSystemClientDispatchEvent");
    }
    pSetInt = (DFSetIntFn)dlsym(RTLD_DEFAULT, "IOHIDEventSetIntegerValue");

    DFLog(@"IOKit %@ · 造点 %@ · 客户端 %@ · 派发 %@ · 改字段 %@",
          io ? @"已加载" : @"打不开",
          pCreateFinger ? @"有" : @"无",
          pClientCreate ? @"有" : @"无",
          pDispatch ? @"有" : @"无",
          pSetInt ? @"有" : @"无");

    void *shotSym = dlsym(RTLD_DEFAULT, "_UICreateScreenUIImage");
    DFLog(@"抓屏符号 _UICreateScreenUIImage：%@", shotSym ? @"有" : @"没有");
    DFLog(@"— 环境自检结束 —");
}

// ---------------- 抓屏 ----------------

typedef UIImage *(*DFShotFn)(void);

static UIImage *DFShotByPrivateAPI(void) {
    void *sym = dlsym(RTLD_DEFAULT, "_UICreateScreenUIImage");
    if (!sym) return nil;
    @try {
        DFShotFn fn = (DFShotFn)sym;
        return fn();
    } @catch (NSException *e) {
        DFLog(@"私有抓屏抛异常：%@", e.reason);
        return nil;
    }
}

static UIImage *DFShotByWindow(void) {
    UIWindow *w = nil;
    for (UIWindow *x in [UIApplication sharedApplication].windows) {
        if (x.isKeyWindow) { w = x; break; }
    }
    if (!w) w = [UIApplication sharedApplication].windows.firstObject;
    if (!w) return nil;
    UIGraphicsBeginImageContextWithOptions(w.bounds.size, NO, 0);
    @try {
        [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:YES];
    } @catch (NSException *e) {
        UIGraphicsEndImageContext();
        return nil;
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

static void DFRunShotTest(void) {
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    UIImage *img = DFShotByPrivateAPI();
    NSString *how = @"私有抓屏";
    if (!img) {
        img = DFShotByWindow();
        how = @"窗口快照";
    }
    double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
    if (!img) {
        DFLog(@"抓屏自检：两条路都失败");
        dispatch_async(dispatch_get_main_queue(), ^{
            gResult.text = @"抓屏：失败";
            gResult.textColor = [UIColor colorWithRed:1 green:0.42 blue:0.42 alpha:1];
        });
        return;
    }
    CGSize px = CGSizeMake(img.size.width * img.scale, img.size.height * img.scale);
    NSData *png = UIImagePNGRepresentation(img);
    [[NSFileManager defaultManager] createDirectoryAtPath:gDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *path = [gDir stringByAppendingPathComponent:@"shot.png"];
    BOOL saved = png ? [png writeToFile:path atomically:YES] : NO;
    DFLog(@"抓屏自检：%@ 成功 %.0fx%.0f · %.0fms · 存盘%@",
          how, px.width, px.height, ms, saved ? @"成功" : @"失败");
    dispatch_async(dispatch_get_main_queue(), ^{
        gThumb.image = img;
        gResult.textColor = [UIColor colorWithRed:0.36 green:0.86 blue:0.56 alpha:1];
        gResult.text = [NSString stringWithFormat:@"抓屏：%@ · %.0fms", how, ms];
    });
}

// ---------------- 点击注入 ----------------

static BOOL DFSendTap(CGPoint pt, BOOL withField) {
    if (!pCreateFinger || !pClientCreate || !pDispatch) return NO;
    static IOHIDEventSystemClientRef client = NULL;
    if (!client) {
        client = pClientCreate(kCFAllocatorDefault);
        if (!client) return NO;
    }
    @try {
        IOHIDEventRef down = pCreateFinger(kCFAllocatorDefault, mach_absolute_time(), 0, 2,
                                           DFMaskRangeTouch, pt.x, pt.y, 0, 1.0, 0, true, true, 0);
        if (!down) return NO;
        if (withField && pSetInt) {
            pSetInt(down, 0x0003000C, 1);
        }
        pDispatch(client, down);
        usleep(60000);
        IOHIDEventRef up = pCreateFinger(kCFAllocatorDefault, mach_absolute_time(), 0, 2,
                                         0, pt.x, pt.y, 0, 0, 0, false, false, 0);
        if (up) pDispatch(client, up);
        return YES;
    } @catch (NSException *e) {
        DFLog(@"注入抛异常：%@", e.reason);
        return NO;
    }
}

static void DFRunTapTest(void) {
    if (!pCreateFinger || !pClientCreate || !pDispatch) {
        DFLog(@"点击自检：IOKit 私有符号缺失，注入不了");
        gResult.text = @"点击：符号缺失";
        gResult.textColor = [UIColor colorWithRed:1 green:0.42 blue:0.42 alpha:1];
        return;
    }
    if (!gTapButton) {
        DFLog(@"点击自检：面板还没准备好");
        return;
    }
    CGPoint pt = [gTapButton.superview convertPoint:gTapButton.center toView:nil];
    CGSize scr = [UIScreen mainScreen].bounds.size;
    DFLog(@"点击自检：目标点 (%.0f, %.0f) · 屏幕 %.0fx%.0f", pt.x, pt.y, scr.width, scr.height);
    gResult.textColor = [UIColor whiteColor];
    gResult.text = @"点击：测试中…";

    NSArray *variants = @[
        @{ @"n": @"A 像素坐标", @"x": @(pt.x), @"y": @(pt.y), @"f": @YES },
        @{ @"n": @"B 归一化坐标", @"x": @(pt.x / scr.width), @"y": @(pt.y / scr.height), @"f": @YES },
        @{ @"n": @"C 像素坐标无附加字段", @"x": @(pt.x), @"y": @(pt.y), @"f": @NO },
    ];

    __block NSInteger idx = 0;
    __block void (^next)(void);

    next = ^{
        if (idx >= (NSInteger)variants.count) {
            DFLog(@"点击自检结束：三套变体全部无反应");
            gResult.textColor = [UIColor colorWithRed:1 green:0.42 blue:0.42 alpha:1];
            gResult.text = @"点击：三套全失败";
            return;
        }
        NSDictionary *v = variants[idx];
        int before = gTapCount;
        DFSendTap(CGPointMake([v[@"x"] doubleValue], [v[@"y"] doubleValue]), [v[@"f"] boolValue]);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            int after = gTapCount;
            if (after > before) {
                DFLog(@"点击自检：变体「%@」生效（计数 %d → %d）", v[@"n"], before, after);
                gResult.textColor = [UIColor colorWithRed:0.36 green:0.86 blue:0.56 alpha:1];
                gResult.text = [NSString stringWithFormat:@"点击：%@ 成功", v[@"n"]];
            } else {
                DFLog(@"变体「%@」无反应", v[@"n"]);
                idx += 1;
                next();
            }
        });
    };
    next();
}

// ---------------- 面板 ----------------

@interface DFProbeTarget : NSObject
- (void)onShot;
- (void)onTap;
- (void)onClose;
- (void)onTapButton:(UIButton *)b;
@end

static DFProbeTarget *gTarget = nil;

@implementation DFProbeTarget

- (void)onShot {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        DFRunShotTest();
    });
}

- (void)onTap {
    DFRunTapTest();
}

- (void)onClose {
    if (gWindow) gWindow.hidden = YES;
}

- (void)onTapButton:(UIButton *)b {
    gTapCount += 1;
    [b setTitle:[NSString stringWithFormat:@"点我（手点一下也行）：%d", gTapCount]
       forState:UIControlStateNormal];
}

@end

static UIButton *DFButton(CGRect f, NSString *title, UIColor *bg) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = f;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    b.backgroundColor = bg;
    b.layer.cornerRadius = 9;
    return b;
}

static void DFBuildUI(void) {
    if (gWindow) {
        gWindow.hidden = NO;
        return;
    }
    if (!gTarget) gTarget = [[DFProbeTarget alloc] init];

    CGRect scr = [UIScreen mainScreen].bounds;
    CGFloat w = 306.0, h = 430.0;

    UIWindowScene *scene = nil;
    for (UIWindow *x in [UIApplication sharedApplication].windows) {
        if (x.windowScene) { scene = x.windowScene; break; }
    }
    UIWindow *win = scene ? [[UIWindow alloc] initWithWindowScene:scene]
                          : [[UIWindow alloc] initWithFrame:scr];
    win.frame = CGRectMake(scr.size.width - w - 10, 80, w, h);
    win.windowLevel = 3000;
    win.backgroundColor = [UIColor clearColor];
    win.rootViewController = [[UIViewController alloc] init];
    win.hidden = NO;
    gWindow = win;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, h)];
    card.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.12 alpha:0.97];
    card.layer.cornerRadius = 14;
    card.layer.masksToBounds = YES;
    card.layer.borderWidth = 1;
    card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
    [win.rootViewController.view addSubview:card];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 11, w - 70, 20)];
    title.text = @"DF 探针 v0.1";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:14];
    [card addSubview:title];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(w - 44, 6, 36, 30);
    [close setTitle:@"×" forState:UIControlStateNormal];
    [close setTitleColor:[UIColor colorWithWhite:1 alpha:0.6] forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:20];
    [close addTarget:gTarget action:@selector(onClose) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:close];

    gInfo = [[UILabel alloc] initWithFrame:CGRectMake(14, 34, w - 28, 34)];
    gInfo.numberOfLines = 2;
    gInfo.textColor = [UIColor colorWithWhite:1 alpha:0.62];
    gInfo.font = [UIFont monospacedSystemFontOfSize:9 weight:UIFontWeightRegular];
    gInfo.text = @"读取环境中…";
    [card addSubview:gInfo];

    CGFloat half = (w - 42) / 2.0;
    UIColor *blue = [UIColor colorWithRed:0.09 green:0.46 blue:0.83 alpha:1];
    UIButton *shot = DFButton(CGRectMake(14, 76, half, 34), @"抓屏自检", blue);
    [shot addTarget:gTarget action:@selector(onShot) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:shot];

    UIButton *tap = DFButton(CGRectMake(28 + half, 76, half, 34), @"点击自检", blue);
    [tap addTarget:gTarget action:@selector(onTap) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:tap];

    gTapButton = DFButton(CGRectMake(14, 120, w - 28, 54), @"点我（手点一下也行）：0",
                          [UIColor colorWithRed:0.55 green:0.35 blue:0.10 alpha:1]);
    [gTapButton addTarget:gTarget action:@selector(onTapButton:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:gTapButton];

    gResult = [[UILabel alloc] initWithFrame:CGRectMake(14, 180, w - 28, 18)];
    gResult.textColor = [UIColor colorWithWhite:1 alpha:0.72];
    gResult.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightMedium];
    gResult.text = @"待测";
    [card addSubview:gResult];

    gThumb = [[UIImageView alloc] initWithFrame:CGRectMake(14, 202, w - 28, 62)];
    gThumb.contentMode = UIViewContentModeScaleAspectFit;
    gThumb.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    gThumb.layer.cornerRadius = 6;
    gThumb.layer.masksToBounds = YES;
    [card addSubview:gThumb];

    gLogView = [[UITextView alloc] initWithFrame:CGRectMake(10, 272, w - 20, h - 286)];
    gLogView.backgroundColor = [UIColor blackColor];
    gLogView.textColor = [UIColor colorWithRed:0.45 green:0.92 blue:0.62 alpha:1];
    gLogView.font = [UIFont monospacedSystemFontOfSize:8.5 weight:UIFontWeightRegular];
    gLogView.editable = NO;
    gLogView.layer.cornerRadius = 6;
    gLogView.text = gLog ?: @"";
    [card addSubview:gLogView];
}

__attribute__((constructor)) static void DFProbeInit(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DFBuildUI();
        DFCheckEnvironment();
    });
}

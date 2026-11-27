#import "FWOverlayRootViewController.h"
#import <WebKit/WebKit.h>
#import <notify.h>

static const CGFloat FWBarHeight = 32;
static const CGFloat FWMinWidth = 150;
static const CGFloat FWMinHeight = 180;

@interface FWOverlayRootViewController () <WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) FWOverlayPrefs *prefs;
@property (nonatomic, strong) UIView *container;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic) int reloadToken;
@property (nonatomic) int dismissToken;
@property (nonatomic) NSInteger sizePreset;
@end

@implementation FWOverlayRootViewController
- (instancetype)initWithPrefs:(FWOverlayPrefs *)prefs
{
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _prefs = prefs ?: [FWOverlayPrefs loadFromStandardDefaults];
        _reloadToken = -1;
        _dismissToken = -1;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    self.container = [[UIView alloc] initWithFrame:CGRectMake(self.prefs.originX, self.prefs.originY,
                                                               self.prefs.width, self.prefs.height)];
    self.container.backgroundColor = UIColor.systemBackgroundColor;
    self.container.layer.cornerRadius = 12;
    self.container.clipsToBounds = YES;
    self.container.layer.borderColor = [UIColor colorWithWhite:0.35 alpha:0.7].CGColor;
    self.container.layer.borderWidth = 0.5;
    [self.view addSubview:self.container];

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.prefs.width, FWBarHeight)];
    bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    bar.backgroundColor = [UIColor colorWithWhite:0.10 alpha:0.96];
    [self.container addSubview:bar];
    UIPanGestureRecognizer *drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    drag.delegate = self;
    [bar addGestureRecognizer:drag];
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(cycleSize:)];
    doubleTap.numberOfTapsRequired = 2;
    doubleTap.delegate = self;
    [bar addGestureRecognizer:doubleTap];
    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(8, 0, self.prefs.width - 80, FWBarHeight)];
    self.titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.titleLabel.font = [UIFont systemFontOfSize:11];
    self.titleLabel.textColor = UIColor.whiteColor;
    self.titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [bar addSubview:self.titleLabel];
    [self addButton:@"⟳" offset:66 action:@selector(reloadPage) toBar:bar];
    [self addButton:@"✕" offset:34 action:@selector(close) toBar:bar];

    WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
    configuration.allowsInlineMediaPlayback = YES;
    self.webView = [[WKWebView alloc] initWithFrame:CGRectMake(0, FWBarHeight, self.prefs.width,
                                                               self.prefs.height - FWBarHeight)
                                      configuration:configuration];
    self.webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.webView.navigationDelegate = self;
    self.webView.UIDelegate = self;
    self.webView.allowsBackForwardNavigationGestures = YES;
    [self.container addSubview:self.webView];
    UILabel *handle = [[UILabel alloc] initWithFrame:CGRectMake(self.prefs.width - 28, self.prefs.height - 28, 28, 28)];
    handle.text = @"◢";
    handle.textColor = UIColor.systemGrayColor;
    handle.textAlignment = NSTextAlignmentCenter;
    handle.backgroundColor = [UIColor.systemBackgroundColor colorWithAlphaComponent:0.75];
    handle.userInteractionEnabled = YES;
    handle.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    [handle addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(resize:)]];
    [self.container addSubview:handle];

    __weak typeof(self) weakSelf = self;
    int reloadToken, dismissToken;
    notify_register_dispatch("com.yg.floatweb.reload", &reloadToken, dispatch_get_main_queue(), ^(int token) {
        [weakSelf reloadFromPrefs];
    });
    notify_register_dispatch("com.yg.floatweb.dismiss", &dismissToken, dispatch_get_main_queue(), ^(int token) {
        [weakSelf setOverlayHidden:YES];
    });
    self.reloadToken = reloadToken;
    self.dismissToken = dismissToken;
    [self loadURL];
}

- (void)addButton:(NSString *)title offset:(CGFloat)offset action:(SEL)action toBar:(UIView *)bar
{
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(bar.bounds.size.width - offset, 0, 32, FWBarHeight);
    button.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:button];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    self.container.frame = [self clampedFrame:self.container.frame];
}

- (CGRect)clampedFrame:(CGRect)frame
{
    CGSize available = self.view.bounds.size;
    if (available.width < 1 || available.height < 1) available = UIScreen.mainScreen.bounds.size;
    frame.size.width = MIN(MAX(frame.size.width, FWMinWidth), available.width);
    frame.size.height = MIN(MAX(frame.size.height, FWMinHeight), available.height);
    frame.origin.x = MIN(MAX(frame.origin.x, 0), MAX(0, available.width - frame.size.width));
    frame.origin.y = MIN(MAX(frame.origin.y, 0), MAX(0, available.height - frame.size.height));
    return frame;
}

- (void)loadURL
{
    NSURL *url = self.prefs.resolvedURL;
    self.titleLabel.text = url.absoluteString ?: @"返回主页设置网址";
    if (url) [self.webView loadRequest:[NSURLRequest requestWithURL:url]];
}

- (void)reloadFromPrefs
{
    self.prefs = [FWOverlayPrefs loadFromStandardDefaults];
    self.container.frame = [self clampedFrame:CGRectMake(self.prefs.originX, self.prefs.originY,
                                                         self.prefs.width, self.prefs.height)];
    [self setOverlayHidden:NO];
    [self loadURL];
}

- (void)close { notify_post("com.yg.floatweb.dismiss"); }
- (void)reloadPage { [self.webView reload]; }
- (void)setOverlayHidden:(BOOL)hidden { self.container.hidden = hidden; }

- (void)drag:(UIPanGestureRecognizer *)gesture
{
    CGPoint delta = [gesture translationInView:self.view];
    CGRect frame = self.container.frame;
    frame.origin.x += delta.x;
    frame.origin.y += delta.y;
    self.container.frame = [self clampedFrame:frame];
    [gesture setTranslation:CGPointZero inView:self.view];
    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled)
        [self.prefs saveFrame:self.container.frame];
}

- (void)resize:(UIPanGestureRecognizer *)gesture
{
    CGPoint delta = [gesture translationInView:self.view];
    CGRect frame = self.container.frame;
    frame.size.width = MIN(MAX(FWMinWidth, frame.size.width + delta.x), self.view.bounds.size.width - frame.origin.x);
    frame.size.height = MIN(MAX(FWMinHeight, frame.size.height + delta.y), self.view.bounds.size.height - frame.origin.y);
    self.container.frame = [self clampedFrame:frame];
    [gesture setTranslation:CGPointZero inView:self.view];
    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled)
        [self.prefs saveFrame:self.container.frame];
}

- (void)cycleSize:(UITapGestureRecognizer *)gesture
{
    NSArray<NSNumber *> *widths = @[@220, @300, @(MIN(420, self.view.bounds.size.width - 20))];
    self.sizePreset = (self.sizePreset + 1) % widths.count;
    CGRect frame = self.container.frame;
    CGFloat ratio = frame.size.height / MAX(frame.size.width, 1);
    frame.size.width = widths[self.sizePreset].doubleValue;
    frame.size.height = frame.size.width * ratio;
    frame = [self clampedFrame:frame];
    [UIView animateWithDuration:0.18 animations:^{ self.container.frame = frame; }];
    [self.prefs saveFrame:frame];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch
{
    return ![touch.view isKindOfClass:UIButton.class];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation
{
    self.titleLabel.text = webView.title.length ? webView.title : webView.URL.host;
}
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
    if (error.code != NSURLErrorCancelled)
        self.titleLabel.text = [NSString stringWithFormat:@"网页加载失败：%ld", (long)error.code];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView
{
    self.titleLabel.text = @"网页进程结束，点 ⟳ 重载";
}
- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
  forNavigationAction:(WKNavigationAction *)navigationAction windowFeatures:(WKWindowFeatures *)windowFeatures
{
    if (!navigationAction.targetFrame) [webView loadRequest:navigationAction.request];
    return nil;
}
- (void)dealloc
{
    if (_reloadToken >= 0) notify_cancel(_reloadToken);
    if (_dismissToken >= 0) notify_cancel(_dismissToken);
}
@end

#import "app.h"

@interface TACornerView : NSView
@property(copy) NSDictionary *settings, *translations;
@property(copy) void (^drop)(NSArray *);
@property(copy) void (^openMain)(void);
@property(weak) NSWindow *anchor;
@property NSImage *logo;
@property NSTimer *monitor;
@property NSInteger idleChange, failed, pending, completed;
@property BOOL processing, attention, targeting, shown, island;
@property NSUInteger revision;
- (void)refresh;
- (void)present:(BOOL)visible;
@end

@implementation TACornerView
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event { if (self.shown) self.openMain(); }
- (BOOL)accessibilityPerformPress {
    if (!self.shown) return NO;
    self.openMain();
    return YES;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    self.targeting = self.shown && (sender.draggingSourceOperationMask & NSDragOperationCopy);
    self.needsDisplay = YES;
    return self.targeting ? NSDragOperationCopy : NSDragOperationNone;
}
- (void)draggingExited:(id<NSDraggingInfo>)sender {
    self.targeting = NO;
    self.needsDisplay = YES;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    [self draggingExited:sender];
    if (!self.shown) return NO;
    NSArray *urls = [sender.draggingPasteboard readObjectsForClasses:@[NSURL.class]
        options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *url in urls) if (url.isFileURL && url.path) [paths addObject:url.path];
    if (self.monitor) {
        self.idleChange = sender.draggingPasteboard.changeCount;
        [self present:NO];
    }
    if (!paths.count) return NO;
    self.drop(paths);
    return YES;
}

- (void)drawRect:(NSRect)dirty {
    BOOL warning = !self.targeting && !self.processing && (self.failed || self.attention);
    NSString *key = self.targeting ? @"corner.active" : self.processing ? @"app.processing" :
        self.failed ? @"app.errorCount" : self.attention ? @"corner.attention" :
        self.pending ? @"corner.pending" : self.completed ? @"corner.completed" : @"corner.drop";
    NSString *count = @(self.failed ?: self.pending ?: self.completed).stringValue;
    NSString *text = [(self.translations[key] ?: Tr(key)) stringByReplacingOccurrencesOfString:@"{count}" withString:count];
    NSString *label = [(self.translations[@"corner.accessible"] ?: Tr(@"corner.accessible")) stringByReplacingOccurrencesOfString:@"{status}" withString:text];
    NSString *help = self.translations[warning ? (self.failed ? @"corner.errorHelp" : @"corner.attentionHelp") : @"corner.help"];
    help = [help stringByReplacingOccurrencesOfString:@"{count}" withString:count];
    if ([self.settings[@"overwrite"] boolValue]) help = [help stringByAppendingFormat:@" %@",self.translations[@"settings.overwriteWarning"]];
    self.toolTip = help;
    self.accessibilityLabel = label;
    self.accessibilityHelp = help;


    NSWorkspace *ws = NSWorkspace.sharedWorkspace;
    BOOL solid = ws.accessibilityDisplayShouldReduceTransparency || ws.accessibilityDisplayShouldIncreaseContrast;
    CGFloat alpha = [self.settings[@"glassEnabled"] boolValue] && !solid ? .78 + .0022 * [self.settings[@"glassOpacity"] doubleValue] : 1;
    CGFloat radius = self.island ? NSHeight(self.bounds)/2 : 12;
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,1,1) xRadius:radius yRadius:radius];
    NSColor *base = [Token(@"base") colorWithAlphaComponent:alpha];
    NSColor *ink = NSColor.whiteColor;
    if (warning || self.targeting) {
        ink = warning ? Hex(0xc82014) : Token(@"base");
        [(warning ? Hex(0xf2f0eb) : Token(@"tint")) setFill];
        [shape fill];
    } else if (self.island || solid || [self.settings[@"backgroundStyle"] isEqual:@"solid"]) {
        [base setFill];
        [shape fill];
    } else {
        NSGradient *gradient = [[NSGradient alloc] initWithColors:@[base,
            [Token(@"middle") colorWithAlphaComponent:alpha],
            [Token(@"end") colorWithAlphaComponent:alpha]]];
        [gradient drawInBezierPath:shape angle:55];
    }
    [[ink colorWithAlphaComponent:warning || self.targeting || solid ? 1 : .22] setStroke];
    shape.lineWidth = self.targeting ? 2 : 1;
    [shape stroke];
    NSRect icon = self.island ? NSMakeRect(16,13,48,48) : NSMakeRect(31,40,44,44);
    if (warning) {
        NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(icon,6,6)];
        circle.lineWidth = 1.5;
        [ink setStroke];
        [circle stroke];
        NSDictionary *attrs = @{NSFontAttributeName:[NSFont systemFontOfSize:self.island ? 26 : 20 weight:NSFontWeightSemibold],
                                NSForegroundColorAttributeName:ink};
        NSSize size = [@"!" sizeWithAttributes:attrs];
        [@"!" drawAtPoint:NSMakePoint(NSMidX(icon)-size.width/2,NSMidY(icon)-size.height/2) withAttributes:attrs];
    } else {
        [self.logo drawInRect:icon];
    }
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.alignment = NSTextAlignmentCenter;
    paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
    [text drawInRect:self.island ? NSMakeRect(76,25,222,24) : NSMakeRect(0,12,NSWidth(self.bounds),20)
      withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:TABodySize weight:NSFontWeightSemibold],
                       NSForegroundColorAttributeName:ink, NSParagraphStyleAttributeName:paragraph}];
}

- (void)present:(BOOL)visible {
    NSWindow *panel = self.window;
    if (self.shown == visible) return;
    self.shown = visible;
    panel.ignoresMouseEvents = !visible;
    NSUInteger revision = ++self.revision;
    if (visible) {
        if (!panel.visible) panel.alphaValue = 0;
        [panel orderFrontRegardless];
    } else {
        self.targeting = NO;
    }
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        panel.alphaValue = visible ? 1 : 0;
        if (!visible) [panel orderOut:nil];
        return;
    }
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = visible ? .24 : .18;
        panel.animator.alphaValue = visible ? 1 : 0;
    } completionHandler:^{
        if (!visible && revision == self.revision) [panel orderOut:nil];
    }];
}

- (void)refresh {
    NSPoint point = NSEvent.mouseLocation;
    NSScreen *screen = self.anchor.screen ?: NSScreen.mainScreen;
    if (self.monitor) {
        NSPasteboard *board = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag];
        BOOL down = (NSEvent.pressedMouseButtons & 1) != 0;
        if (!down) self.idleChange = board.changeCount;
        // A drag pasteboard retains the previous session's types after mouse-up.
        if (!down || board.changeCount == self.idleChange ||
            ![board availableTypeFromArray:@[NSPasteboardTypeFileURL, @"NSFilenamesPboardType"]]) {
            [self present:NO];
            return;
        }
        // Query file types only; do not read pasteboard contents until the actual drop.
        if (![board canReadObjectForClasses:@[NSURL.class] options:@{
            NSPasteboardURLReadingFileURLsOnlyKey:@YES,
            NSPasteboardURLReadingContentsConformToTypesKey:@[@"public.png", @"public.jpeg", @"org.webmproject.webp", @"public.avif", @"public.folder"]
        }]) {
            [self present:NO];
            return;
        }
        for (NSScreen *candidate in NSScreen.screens) {
            if (NSPointInRect(point, candidate.frame)) { screen = candidate; break; }
        }
    }
    if (!screen) { [self present:NO]; return; }
    NSRect area = screen.visibleFrame;
    NSString *corner = self.settings[@"dropCorner"];
    self.island = [corner isEqual:@"topCenter"];
    NSData *name=[corner dataUsingEncoding:NSUTF8StringEncoding];
    double bounds[]={NSMinX(area),NSMinY(area),NSWidth(area),NSHeight(area)};
    double mouse[]={point.x,point.y}, rect[4];
    if ((self.monitor && !NSPointInRect(point,screen.frame)) ||
        !ta_corner(name.bytes,name.length,bounds,4,mouse,2,self.monitor!=nil,rect,4)) {
        [self present:NO];
        return;
    }
    NSRect frame=NSMakeRect(round(rect[0]),round(rect[1]),rect[2],rect[3]);
    if (!NSEqualRects(frame,self.window.frame)) [self.window setFrame:frame display:NO];
    self.frame = NSMakeRect(3,3,frame.size.width-6,frame.size.height-6);
    NSVisualEffectView *back = (NSVisualEffectView *)self.superview.subviews.firstObject;
    BOOL glass = [self.settings[@"glassEnabled"] boolValue] &&
        !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency &&
        !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    back.hidden = !glass;
    back.frame = self.frame;
    back.layer.cornerRadius = self.island ? 37 : 12;
    [self present:YES];
}

- (void)changedScreen:(NSNotification *)note { [self refresh]; self.needsDisplay = YES; }
@end

static NSPanel *panel;
static TACornerView *target;

void TAStopCorner(void) {
    [target.monitor invalidate];
    if (target) {
        [NSNotificationCenter.defaultCenter removeObserver:target];
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:target];
    }
    [panel orderOut:nil];
    panel = nil;
    target = nil;
}

void TASetCorner(NSDictionary *settings, NSDictionary *queue, NSDictionary *translations, NSWindow *mainWindow,
                 void (^drop)(NSArray *), void (^openMain)(void)) {
    if (![settings[@"cornerEnabled"] boolValue]) { TAStopCorner(); return; }
    if (!panel) {
        panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,112,104)
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        // The first idle refresh has no visibility transition, so start click-through.
        panel.ignoresMouseEvents = YES;
        panel.level = NSFloatingWindowLevel;
        panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
        panel.hidesOnDeactivate = NO;
        panel.opaque = NO;
        panel.backgroundColor = NSColor.clearColor;
        panel.hasShadow = YES;
        panel.releasedWhenClosed = NO;
        NSVisualEffectView *back = [NSVisualEffectView new];
        back.wantsLayer = YES;
        back.layer.masksToBounds = YES;
        back.state = NSVisualEffectStateActive;
        back.blendingMode = NSVisualEffectBlendingModeBehindWindow;
        [panel.contentView addSubview:back];
        target = [TACornerView new];
        target.accessibilityElement = YES;
        target.accessibilityRole = NSAccessibilityButtonRole;
        [target registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
        [panel.contentView addSubview:target];
        [NSNotificationCenter.defaultCenter addObserver:target selector:@selector(changedScreen:) name:NSWindowDidChangeScreenNotification object:mainWindow];
        [NSNotificationCenter.defaultCenter addObserver:target selector:@selector(changedScreen:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:target selector:@selector(changedScreen:) name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    }
    target.anchor = mainWindow;
    target.settings = settings;
    target.logo = Mascot(settings);
    target.translations = translations[settings[@"language"] ?: @"vi"] ?: translations;
    target.drop = drop;
    target.openMain = openMain;
    target.failed = target.pending = target.completed = 0;
    target.processing = NO;
    target.attention = [queue[@"notice"] isKindOfClass:NSString.class] && [queue[@"notice"] length] > 0;
    for (NSDictionary *job in queue[@"jobs"]) {
        NSString *state = job[@"state"];
        if ([state isEqual:@"failed"]) target.failed++;
        if ([state isEqual:@"queued"]) target.pending++;
        if ([state isEqual:@"completed"]) target.completed++;
        if ([state isEqual:@"processing"]) target.processing = YES;
    }
    if (![settings[@"cornerMode"] isEqual:@"always"]) {
        if (!target.monitor) {
            target.idleChange = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag].changeCount;
            target.monitor = [NSTimer timerWithTimeInterval:.12 repeats:YES block:^(NSTimer *timer) { [target refresh]; }];
            [NSRunLoop.mainRunLoop addTimer:target.monitor forMode:NSRunLoopCommonModes];
        }
    } else {
        [target.monitor invalidate];
        target.monitor = nil;
    }
    [target refresh];
    target.needsDisplay = YES;
}

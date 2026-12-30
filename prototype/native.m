// AppKit boundary. Blood owns the compression policy and output naming.
#import <AppKit/AppKit.h>

typedef int (*TinyCompress)(const unsigned char *, size_t);

@interface TinyDropView : NSView <NSWindowDelegate, NSApplicationDelegate>
@property(nonatomic) TinyCompress compress;
@property(nonatomic, assign) NSTextField *result;
@property(nonatomic, assign) NSButton *picker;
@property(nonatomic) BOOL highlighted;
@property(nonatomic) BOOL busy;
@property(nonatomic) BOOL testing;
@property(nonatomic) int exitCode;
@end

@implementation TinyDropView
- (void)drawRect:(NSRect)dirty {
    NSColor *blue = [NSColor colorWithSRGBRed:0.04 green:0.31 blue:0.65 alpha:1];
    NSColor *green = [NSColor colorWithSRGBRed:0.02 green:0.47 blue:0.34 alpha:1];
    NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:blue endingColor:green];
    [gradient drawInRect:self.bounds angle:-30];
    [gradient release];
    NSBezierPath *target = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 16, 16)
                                                           xRadius:14 yRadius:14];
    [[NSColor.whiteColor colorWithAlphaComponent:self.highlighted ? 1 : 0.55] setStroke];
    target.lineWidth = self.highlighted ? 3 : 1;
    [target stroke];
}

- (void)prepare {
    [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    NSString *asset = [NSBundle.mainBundle pathForResource:@"dino" ofType:@"png"];
    NSImage *logo = [[NSImage alloc] initWithContentsOfFile:asset ?: [NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"dino.png"]];
    NSImageView *image = [NSImageView imageViewWithImage:logo ?: [NSImage imageWithSystemSymbolName:@"photo.stack" accessibilityDescription:nil]];
    image.frame = NSMakeRect(160, 136, 80, 80);
    image.imageScaling = NSImageScaleProportionallyUpOrDown;
    [self addSubview:image];
    [logo release];

    self.result = [NSTextField labelWithString:@"Drop images here"];
    self.result.frame = NSMakeRect(24, 94, 352, 24);
    self.result.font = [NSFont systemFontOfSize:16 weight:NSFontWeightSemibold];
    self.result.textColor = NSColor.whiteColor;
    self.result.alignment = NSTextAlignmentCenter;
    [self addSubview:self.result];

    self.picker = [NSButton buttonWithTitle:@"Choose Images…" target:self action:@selector(choose:)];
    self.picker.keyEquivalent = @"o";
    self.picker.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    [self.picker sizeToFit];
    self.picker.frameOrigin = NSMakePoint((400 - self.picker.frame.size.width) / 2, 44);
    [self addSubview:self.picker];
}

- (void)processURLs:(NSArray<NSURL *> *)urls {
    if (self.busy || !urls.count) return;
    self.busy = YES;
    self.picker.enabled = NO;
    self.result.stringValue = @"Compressing…";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int saved = 0, skipped = 0, failed = 0;
        for (NSURL *url in urls) @autoreleasepool {
            const char *file = url.fileSystemRepresentation;
            int code = file ? self.compress((const unsigned char *)file, strlen(file)) : -1;
            if (code == 0) saved++;
            else if (code == 1) skipped++;
            else failed++;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            self.picker.enabled = YES;
            self.result.stringValue = [NSString stringWithFormat:@"%d saved · %d skipped · %d failed", saved, skipped, failed];
            if (self.testing) {
                puts(self.result.stringValue.UTF8String);
                self.exitCode = failed ? 1 : 0;
                [self.window close];
            }
        });
    });
}

- (void)choose:(id)sender {
    NSOpenPanel *panel = NSOpenPanel.openPanel;
    panel.allowsMultipleSelection = YES;
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response == NSModalResponseOK) [self processURLs:panel.URLs];
    }];
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    self.highlighted = !self.busy && (sender.draggingSourceOperationMask & NSDragOperationCopy);
    self.needsDisplay = YES;
    return self.highlighted ? NSDragOperationCopy : NSDragOperationNone;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender {
    self.highlighted = NO;
    self.needsDisplay = YES;
}

- (BOOL)acceptDrop:(NSPasteboard *)board {
    NSArray *urls = [board readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
    if (self.busy || !urls.count) return NO;
    [self processURLs:urls];
    return YES;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    [self draggingExited:sender];
    return [self acceptDrop:sender.draggingPasteboard];
}

- (BOOL)windowShouldClose:(NSWindow *)sender { return !self.busy; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    return self.busy ? NSTerminateCancel : NSTerminateNow;
}
- (void)windowWillClose:(NSNotification *)notification {
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}
@end

int tiny_window(TinyCompress compress) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *fixture = NSProcessInfo.processInfo.environment[@"TINY_ASSETS_QA_DROP"];
        [NSApp setActivationPolicy:fixture ? NSApplicationActivationPolicyAccessory : NSApplicationActivationPolicyRegular];
        NSRect frame = NSMakeRect(0, 0, 400, 248);
        NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
            backing:NSBackingStoreBuffered defer:NO];
        window.releasedWhenClosed = NO;
        window.title = @"Tiny Assets";
        TinyDropView *view = [[TinyDropView alloc] initWithFrame:frame];
        view.compress = compress;
        view.testing = fixture != nil;
        window.contentView = view;
        window.delegate = view;
        NSApp.delegate = view;
        [view prepare];
        [window center];
        NSMenu *menu = [[NSMenu alloc] init];
        NSMenuItem *app = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];
        app.submenu = [[[NSMenu alloc] init] autorelease];
        [app.submenu addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
        [app.submenu addItemWithTitle:@"Quit Tiny Assets" action:@selector(terminate:) keyEquivalent:@"q"];
        NSApp.mainMenu = menu;
        [menu release];
        if (fixture) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
                [board writeObjects:@[[NSURL fileURLWithPath:fixture]]];
                if (![view acceptDrop:board]) {
                    view.exitCode = 2;
                    [window close];
                }
                [board releaseGlobally];
            });
        } else {
            [window makeKeyAndOrderFront:nil];
            [NSApp activateIgnoringOtherApps:YES];
        }
        [NSApp run];
        int code = view.exitCode;
        NSApp.delegate = nil;
        window.delegate = nil;
        [view release];
        [window release];
        return code;
    }
}

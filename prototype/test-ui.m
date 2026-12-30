#import "app.h"
static id Find(NSView *view, NSString *key) {
    if ([view.identifier isEqual:key]) return view;
    for (NSView *child in view.subviews) {
        id result=Find(child,key);
        if (result) return result;
    }
    return nil;
}
static void Capture(NSView *view, NSRect rect, NSString *name) {
    NSBitmapImageRep *image=[view bitmapImageRepForCachingDisplayInRect:rect];
    [view cacheDisplayInRect:rect toBitmapImageRep:image];
    [[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
        writeToFile:[NSProcessInfo.processInfo.environment[@"TINY_ASSETS_DATA"] stringByAppendingPathComponent:name] atomically:YES];
}
static NSTextField *QualityField(NSView *root) {
    NSView *toggle=Find(root,@"autoParallel");
    for (NSView *view in toggle.superview.subviews)
        if ([view isKindOfClass:NSTextField.class] && [view.identifier isEqual:@"quality"]) return (NSTextField *)view;
    return nil;
}
static void TestSettingsResize(Tiny *app) {
    NSWindow *window=app.window;
    NSRect original=window.frame;
    NSView *toggle=Find(app.preferences,@"autoParallel");
    CGFloat inset=NSWidth(app.preferences.bounds)-NSMaxX([toggle convertRect:toggle.bounds toView:app.preferences]);
    NSTextField *quality=QualityField(app.preferences);
    NSString *saved=quality.stringValue;
    [quality scrollRectToVisible:quality.bounds];
    [quality selectText:nil];
    NSText *editor=quality.currentEditor;
    NSCAssert(editor,@"Quality field did not enter editing");
    editor.string=@"73";
    editor.selectedRange=NSMakeRange(1,1);
    for (int pass=0;pass<2;pass++) {
        if (!pass) [window setContentSize:NSMakeSize(760,680)];
        else [window setFrame:original display:YES];
        [window displayIfNeeded];
        NSView *root=app.preferences;
        NSView *sidebar=Find(root,@"settings.sidebar");
        NSCAssert(sidebar && NSMaxY(sidebar.frame)==NSHeight(root.bounds),@"Sidebar did not fill Settings height");
        toggle=Find(root,@"autoParallel");
        CGFloat right=NSMaxX([toggle convertRect:toggle.bounds toView:root]);
        NSCAssert(fabs(NSWidth(root.bounds)-right-inset)<1,@"Settings controls lost right alignment");
        editor=QualityField(app.preferences).currentEditor;
        NSCAssert(editor && [editor.string isEqual:@"73"] && NSEqualRanges(editor.selectedRange,NSMakeRange(1,1)),
                  @"Resize interrupted quality editing");
        if (!pass) Capture(root,NSMakeRect(0,NSHeight(root.bounds)-220,NSWidth(root.bounds),220),@"settings-resize.png");
    }
    editor.string=saved;
    [window makeFirstResponder:nil];
}
static void CaptureToolbar(NSWindow *window, NSString *name) {
    [window displayIfNeeded];
    NSView *frame=window.contentView.superview;
    NSCAssert(frame,@"Missing frame for %@",name);
    Capture(frame,NSMakeRect(0,frame.isFlipped ? 0 : NSHeight(frame.bounds)-72,NSWidth(frame.bounds),72),name);
}
static void TestSettingsNavigation(Tiny *app) {
    NSWindow *window=app.window;
    [Find(app.preferences,@"pane.general") performClick:nil];
    NSCAssert([app.pane isEqual:@"general"],@"Sidebar did not open General");
    [Find(app.preferences,@"pane.images") performClick:nil];
    NSCAssert([app.pane isEqual:@"images"],@"Sidebar did not restore Images");
    [Find(app.preferences,@"closeSettings") performClick:nil];
    NSCAssert(!app.preferences && window.visible,@"Close should dismiss only Settings");
    CaptureToolbar(app.window,@"main-toolbar.png");
    NSDictionary *queue = app.queue;
    id watch = app.settings[@"watchEnabled"];
    app.queue = @{@"jobs":@[@{}]};
    app.settings[@"watchEnabled"] = @YES;
    [app updateHeader:app.window];
    CaptureToolbar(app.window,@"active-toolbar.png");
    NSView *actions = Find(window.contentView,@"windowActions");
    NSButton *add = Find(actions,@"files"), *folder = Find(actions,@"automation");
    NSCAssert(add && folder && !add.hidden && !folder.hidden && Find(actions,@"settings"),@"Missing queue actions");
    app.queue = queue;
    app.settings[@"watchEnabled"] = watch;
    [app updateHeader:app.window];
    NSCAssert(add.hidden && folder.hidden,@"Stale queue actions");
    [window displayIfNeeded];
    NSCAssert(!window.toolbar && window.titleVisibility==NSWindowTitleHidden && window.titlebarAppearsTransparent,
              @"Unexpected native title or toolbar");
    for (NSNumber *kind in @[@(NSWindowCloseButton),@(NSWindowMiniaturizeButton),@(NSWindowZoomButton)]) {
        NSButton *control=[window standardWindowButton:kind.unsignedIntegerValue];
        NSCAssert(control && !control.hiddenOrHasHiddenAncestor && !NSIsEmptyRect(control.visibleRect),
                  @"Missing window control %@",kind);
    }
    NSCAssert(!(NSApp.presentationOptions & (NSApplicationPresentationAutoHideMenuBar | NSApplicationPresentationHideMenuBar)),
              @"Main window changed menu bar visibility");
    NSButton *settings=Find(actions,@"settings");
    NSView *frame=window.contentView.superview;
    NSPoint center=NSMakePoint(NSMidX(settings.bounds),NSMidY(settings.bounds));
    NSView *hit=[frame hitTest:[settings convertPoint:center toView:frame.superview]];
    NSCAssert(settings && settings.enabled && (hit==settings || [hit isDescendantOf:settings]),
              @"Window frame intercepted the Settings button");
    [settings performClick:nil];
    NSCAssert(app.preferences.window==window,@"Reopened Settings escaped the main window");
    for (NSString *key in @[@"quality.speed",@"quality.80"]) {
        NSNumber *speed=@([key isEqual:@"quality.speed"]);
        NSButton *choice=Find(app.preferences,key);
        NSCAssert(choice,@"Missing compression mode %@",key);
        [choice performClick:nil];
        if (speed.boolValue) {
            [window displayIfNeeded];
            Capture(app.preferences,NSMakeRect(0,0,NSWidth(app.preferences.bounds),270),@"speed.png");
        }
        Tiny *loaded=[Tiny new];
        for (Tiny *profile in @[app,loaded])
            NSCAssert([profile.settings[@"quality"] isEqual:@80] && [profile.settings[@"speedPriority"] isEqual:speed],
                      @"Compression mode did not persist for %@",key);
    }
}
static NSUInteger MountedHistoryRows(NSView *view) {
    NSUInteger count=[view.identifier hasPrefix:@"history."] && [view isKindOfClass:NSButton.class];
    for (NSView *child in view.subviews) count+=MountedHistoryRows(child);
    return count;
}
static void TestHistoryPages(Tiny *app) {
    for (NSUInteger last=49; ; last=MIN(last+50,129)) {
        NSScrollView *scroll=app.preferences.subviews.lastObject;
        NSView *document=scroll.documentView;
        [document scrollPoint:NSMakePoint(0,MAX(0,NSHeight(document.bounds)-NSHeight(scroll.contentView.bounds)))];
        [app.window displayIfNeeded];
        NSString *key=[NSString stringWithFormat:@"history.%lu",last];
        NSButton *row=Find(document,key);
        NSCAssert(row && !Find(document,@"history.photo"),@"History did not virtualize through %@",key);
        NSUInteger mounted=MountedHistoryRows(document);
        printf("History: %lu loaded, %lu mounted\n",last+1,mounted);
        NSCAssert(mounted>0 && mounted<50,@"Mounted %lu History rows",mounted);
        NSButton *more=Find(app.preferences,@"loadMoreHistory");
        if (last==129) {
            NSCAssert(!more,@"No further events should be available");
            [row performClick:nil];
            NSCAssert(Find(app.preferences,@"historyDetail.129"),@"Last row did not expand");
            [Find(app.preferences,key) performClick:nil];
            break;
        }
        NSCAssert(more && app.historyLimit==last+1,@"Incorrect page boundary at %@",key);
        [more performClick:nil];
    }
}
static void TestHistory(Tiny *app) {
    NSDictionary *saved=app.queue;
    NSMutableDictionary *queue=[saved mutableCopy];
    queue[@"history"]=@[
        @{@"id":@"photo",@"timestamp":@"2026-12-30T11:42:00Z",@"action":@"compressed",
          @"file":@"/Pictures/Đà Lạt/Hoàng hôn.jpg",@"outputPath":@"/Pictures/Đà Lạt/Hoàng hôn-tinified.jpg",
          @"originalBytes":@1853200,@"outputBytes":@630000},
        @{@"id":@"missing",@"timestamp":@"2026-12-30T11:41:00Z",@"action":@"failed",
          @"file":@"/Pictures/東京.png",@"error":@"error.invalidPath"},
        @{@"id":@"watch",@"timestamp":@"2026-12-30T11:40:00Z",@"action":@"watchStarted",@"file":@"/Pictures"}
    ];
    NSMutableArray *events=[queue[@"history"] mutableCopy];
    for (NSUInteger i=events.count;i<130;i++) {
        NSString *eventID=[NSString stringWithFormat:@"%lu",i];
        [events addObject:@{@"id":eventID,@"action":@"detected",@"timestamp":@"2026-12-30T11:39:00Z",
            @"file":[NSString stringWithFormat:@"/Pictures/%@.png",eventID]}];
    }
    queue[@"history"]=events;
    app.queue=queue;
    NSWindow *window=app.window;
    [Find(app.preferences,@"pane.history") performClick:nil];
    [window displayIfNeeded];
    NSCAssert(app.historyLimit==50 && MountedHistoryRows(app.preferences)<50,@"History should start with one virtual page");
    NSButton *row=Find(app.preferences,@"history.photo");
    NSCAssert(row && !Find(app.preferences,@"historyDetail.photo"),@"History should start collapsed");
    [row performClick:nil];
    NSCAssert(Find(app.preferences,@"historyDetail.photo") && !Find(app.preferences,@"historyDetail.missing"),
              @"Only the clicked event should expand");
    [window displayIfNeeded];
    NSButton *tab=Find(app.preferences,@"pane.general");
    [tab updateTrackingAreas];
    NSCAssert(tab.trackingAreas.count,@"Settings tab missing hover tracking");
    NSEvent *(^hover)(NSEventType) = ^NSEvent *(NSEventType type) {
        return [NSEvent enterExitEventWithType:type location:NSZeroPoint modifierFlags:0 timestamp:0
            windowNumber:window.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:NULL];
    };
    [tab mouseEntered:hover(NSEventTypeMouseEntered)];
    [window displayIfNeeded];
    Capture(app.preferences,NSMakeRect(0,0,NSWidth(app.preferences.bounds),362),@"blood-history.png");
    [tab mouseExited:hover(NSEventTypeMouseExited)];
    [Find(app.preferences,@"history.photo") performClick:nil];
    NSCAssert(!Find(app.preferences,@"historyDetail.photo"),@"Second click should collapse the event");
    TestHistoryPages(app);
    [Find(app.preferences,@"pane.general") performClick:nil];
    [Find(app.preferences,@"pane.history") performClick:nil];
    NSCAssert(app.historyLimit==50 && Find(app.preferences,@"history.photo"),@"History should reopen at the first page");
    app.queue=saved;
}
void TestUI(Tiny *app) {
    NSCAssert(NSProcessInfo.processInfo.environment[@"TINY_ASSETS_DATA"],@"Need temporary profile");
    NSCAssert([NSApp.appearance.name isEqual:NSAppearanceNameDarkAqua],@"Expected dark appearance");
    app.settings[@"language"]=@"vi";
    NSCAssert([app.settings[@"theme"] isEqual:@"blood"],@"Blood should be the default");
    [app persist:@{@"theme":@"classic",@"backgroundStyle":@"gradient",@"quality":@65} file:@"settings.json"];
    Tiny *legacy = [Tiny new];
    NSCAssert([legacy.settings[@"theme"] isEqual:@"blood"] && [legacy.settings[@"backgroundStyle"] isEqual:@"solid"] &&
        [legacy.settings[@"quality"] isEqual:@65],@"Classic migration should preserve quality");
    app.settings[@"cornerEnabled"]=@YES;
    app.settings[@"dropCorner"]=@"topCenter";
    [app render];
    NSPanel *panel=nil;
    for (NSWindow *window in NSApp.windows)
        if ([window isKindOfClass:NSPanel.class] && window.level==NSFloatingWindowLevel) panel=(NSPanel *)window;
    NSCAssert([app.settings[@"cornerMode"] isEqual:@"nearby"] && panel && !panel.visible && panel.ignoresMouseEvents,@"Idle corner panel visible");
    app.settings[@"cornerMode"]=@"always"; [app render];
    NSCAssert(panel && !panel.keyWindow && NSWidth(panel.frame)==320,@"Notch panel failed");
    app.settings[@"dropCorner"]=@"bottomLeft"; [app render];
    NSCAssert(NSWidth(panel.frame)==112,@"Corner size failed");
    app.settings[@"cornerMode"]=@"nearby"; [app render];
    NSCAssert(panel.ignoresMouseEvents,@"Hidden panel captured clicks");
    app.settings[@"cornerEnabled"]=@NO;
    app.settings[@"notificationsEnabled"]=@NO;
    [app changed];
    [app action:Button(@"",@"settings",app)];
    [app.window displayIfNeeded]; [app.preferences displayIfNeeded];
    NSCAssert(app.preferences.window==app.window && [app.preferences isDescendantOf:app.window.contentView],
              @"Settings must be an in-window modal");
    NSRect visible = app.window.screen.visibleFrame;
    NSRect frame = app.window.frame;
    NSCAssert(fabs(NSWidth(frame)-MIN(1140,NSWidth(visible))) < 1 &&
              fabs(NSHeight(frame)-MIN(1020,NSHeight(visible))) < 1,@"Unexpected launch frame %@",NSStringFromRect(frame));
    printf("Initial window %.0f x %.0f pt\n",NSWidth(frame),NSHeight(frame));
    TestSettingsResize(app);
    TestSettingsNavigation(app);
    NSScrollView *scroll=app.preferences.subviews.lastObject;
    [scroll.documentView scrollPoint:NSMakePoint(0,200)];
    [app.preferences displayIfNeeded];
    Capture(app.preferences,NSMakeRect(0,0,NSWidth(app.preferences.bounds),290),@"blood-controls.png");
    [scroll.documentView scrollPoint:NSZeroPoint];
    NSButton *mode=Find(app.preferences,@"autoParallel");
    NSCAssert(mode && mode.state==NSControlStateValueOn,@"Auto should default on");
    [mode performClick:nil];
    Tiny *manual=[Tiny new];
    NSCAssert([manual.settings[@"autoParallel"] isEqual:@NO],@"Serial selection did not persist");
    mode=Find(app.preferences,@"autoParallel");
    [mode performClick:nil];
    NSCAssert([app.settings[@"autoParallel"] boolValue],@"Auto failed to re-enable");
    for (NSString *language in @[@"vi",@"ja",@"en"]) {
        app.settings[@"language"]=language;
        for (NSString *pane in @[@"images",@"general",@"automation",@"history"]) {
            app.pane=pane;
            [app settingsView];
            NSCAssert([app.preferences.identifier isEqual:pane],@"Pane failed");
        }
    }
    app.settings[@"language"]=@"vi";
    app.pane=@"general"; [app settingsView];
    NSCAssert(!Find(app.preferences,@"theme") && !Find(app.preferences,@"backgroundStyle"),@"Obsolete appearance controls");
    NSCAssert(Mascot(app.settings) && app.tray.button.image,@"Blood mascot missing");
    [app.tray.button.window.contentView layoutSubtreeIfNeeded];
    CGFloat width=NSWidth(app.tray.button.frame);
    NSCAssert(NSEqualSizes(app.tray.button.image.size,NSMakeSize(19,19)),@"Unexpected menu icon size");
    printf("Menu bar button %.1f pt, bar %.1f pt\n",width,NSStatusBar.systemStatusBar.thickness);
    NSCAssert(width>0 && width<=NSStatusBar.systemStatusBar.thickness+12,@"Menu bar item too wide");
    TestHistory(app);
    app.pane=@"images"; [app settingsView];
    [app.preferences displayIfNeeded];
    Capture(app.preferences,NSMakeRect(0,0,NSWidth(app.preferences.bounds),340),@"blood-settings.png");
    [Find(app.preferences,@"quality.speed") performClick:nil];
    NSDictionary *speedPreset=Preset(app.settings);
    NSCAssert([speedPreset[@"speedPriority"] boolValue],@"Speed missing from preset");
    app.settings[@"speedPriority"]=@NO;
    app.settings[@"quality"]=@67;
    app.settings[@"format"]=@"webp";
    app.settings[@"overwrite"]=@YES;
    [app settingsView];
    NSTimer *fill=[NSTimer timerWithTimeInterval:.2 repeats:NO block:^(NSTimer *timer){
        NSWindow *modal=NSApp.modalWindow;
        NSCAssert(modal,@"Missing preset sheet");
        NSTextField *name=Find(modal.contentView,@"presetName");
        NSCAssert(name,@"Missing preset editor");
        [modal makeFirstResponder:nil];
        name.stringValue=@"Web";
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:fill forMode:NSModalPanelRunLoopMode];
    [app setting:Find(app.preferences,@"savePreset")];
    NSCAssert(app.presets[@"Web"] && !app.presets[@"Web"][@"overwrite"],@"Save failed");
    app.settings[@"quality"]=@80;
    app.settings[@"overwrite"]=@NO;
    [app settingsView];
    NSPopUpButton *presets=Find(app.preferences,@"presets");
    [presets selectItemWithTitle:@"Web"]; [app setting:presets];
    NSCAssert([app.settings[@"quality"] integerValue]==67 && ![app.settings[@"overwrite"] boolValue],@"Preset failed");
    Tiny *loaded=[Tiny new];
    NSCAssert([loaded.selectedPreset isEqual:@"Web"] && [loaded.settings[@"theme"] isEqual:@"blood"],@"Persistence failed");
    [app.window displayIfNeeded]; [app.preferences displayIfNeeded];
    Capture(app.preferences,NSMakeRect(0,0,NSWidth(app.preferences.bounds),340),@"presets.png");
    [app.window performClose:nil];
    NSCAssert(!app.preferences && app.window.visible,@"⌘W should dismiss only the modal");
    [app.window displayIfNeeded];
    CaptureToolbar(app.window,@"toolbar.png");
    Capture(app.window.contentView,NSMakeRect(NSMidX(app.window.contentView.bounds)-200,NSMidY(app.window.contentView.bounds)-155,400,275),@"drop.png");
    puts("Native Settings, theme, preset and restart passed");
}

// Exercise the normal visible window and queue. Only linked into the QA bundle.
void BenchGUI(Tiny *app) {
    NSString *dir=NSProcessInfo.processInfo.environment[@"TA_BENCH_DIR"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [app.window displayIfNeeded];
        NSCAssert(app.window.visible,@"No GUI");
        puts("TA_READY"); fflush(stdout);
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        char line[32];
        while (fgets(line,sizeof line,stdin)) {
            if (!strcmp(line,"quit\n")) break;
            if (strcmp(line,"go\n")) continue;
            dispatch_async(dispatch_get_main_queue(), ^{
                [app enqueue:@[[dir stringByAppendingPathComponent:@"input"]] watch:NO];
                [NSTimer scheduledTimerWithTimeInterval:.016 repeats:YES block:^(NSTimer *timer) {
                    if ([app.queue[@"jobs"] count]!=4 || app.running) return;
                    for (NSDictionary *job in app.queue[@"jobs"]) {
                        if ([job[@"state"] isEqual:@"failed"]) exit(2);
                        if (![job[@"state"] isEqual:@"completed"]) return;
                    }
                    [timer invalidate];
                    [app.window displayIfNeeded];
                    puts("TA_DONE"); fflush(stdout);
                }];
            });
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
    });
}

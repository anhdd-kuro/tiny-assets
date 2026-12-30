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
    app.queue=queue;
    NSWindow *window=app.preferences;
    [Find(window.contentView,@"pane.history") performClick:nil];
    NSButton *row=Find(window.contentView,@"history.photo");
    NSCAssert(row && !Find(window.contentView,@"historyDetail.photo"),@"History should start collapsed");
    [row performClick:nil];
    NSCAssert(Find(window.contentView,@"historyDetail.photo") && !Find(window.contentView,@"historyDetail.missing"),
              @"Only the clicked event should expand");
    [window displayIfNeeded];
    NSButton *tab=Find(window.contentView,@"pane.general");
    [tab updateTrackingAreas];
    NSCAssert(tab.trackingAreas.count,@"Settings tab missing hover tracking");
    NSEvent *(^hover)(NSEventType) = ^NSEvent *(NSEventType type) {
        return [NSEvent enterExitEventWithType:type location:NSZeroPoint modifierFlags:0 timestamp:0
            windowNumber:window.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:NULL];
    };
    [tab mouseEntered:hover(NSEventTypeMouseEntered)];
    [window displayIfNeeded];
    Capture(window.contentView,NSMakeRect(0,0,NSWidth(window.contentView.bounds),362),@"blood-history.png");
    [tab mouseExited:hover(NSEventTypeMouseExited)];
    [Find(window.contentView,@"history.photo") performClick:nil];
    NSCAssert(!Find(window.contentView,@"historyDetail.photo"),@"Second click should collapse the event");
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
    NSScrollView *scroll=app.preferences.contentView.subviews.lastObject;
    [scroll.documentView scrollPoint:NSMakePoint(0,200)];
    [app.preferences displayIfNeeded];
    Capture(app.preferences.contentView,NSMakeRect(178,0,582,290),@"blood-controls.png");
    [scroll.documentView scrollPoint:NSZeroPoint];
    NSButton *mode=Find(app.preferences.contentView,@"autoParallel");
    NSCAssert(mode && mode.state==NSControlStateValueOn,@"Auto should default on");
    [mode performClick:nil];
    Tiny *manual=[Tiny new];
    NSCAssert([manual.settings[@"autoParallel"] isEqual:@NO],@"Serial selection did not persist");
    mode=Find(app.preferences.contentView,@"autoParallel");
    [mode performClick:nil];
    NSCAssert([app.settings[@"autoParallel"] boolValue],@"Auto failed to re-enable");
    for (NSString *language in @[@"vi",@"ja",@"en"]) {
        app.settings[@"language"]=language;
        for (NSString *pane in @[@"images",@"general",@"automation",@"history"]) {
            app.pane=pane;
            [app settingsView];
            NSCAssert([app.preferences.contentView.identifier isEqual:pane],@"Pane failed");
        }
    }
    app.settings[@"language"]=@"vi";
    app.pane=@"general"; [app settingsView];
    NSCAssert(!Find(app.preferences.contentView,@"theme") && !Find(app.preferences.contentView,@"backgroundStyle"),@"Obsolete appearance controls");
    NSCAssert(Mascot(app.settings) && app.tray.button.image,@"Blood mascot missing");
    [app.tray.button.window.contentView layoutSubtreeIfNeeded];
    CGFloat width=NSWidth(app.tray.button.frame);
    NSCAssert(NSEqualSizes(app.tray.button.image.size,NSMakeSize(19,19)),@"Unexpected menu icon size");
    printf("Menu bar button %.1f pt, bar %.1f pt\n",width,NSStatusBar.systemStatusBar.thickness);
    NSCAssert(width>0 && width<=NSStatusBar.systemStatusBar.thickness+12,@"Menu bar item too wide");
    TestHistory(app);
    app.pane=@"images"; [app settingsView];
    [app.preferences displayIfNeeded];
    Capture(app.preferences.contentView,NSMakeRect(0,0,760,340),@"blood-settings.png");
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
    [app setting:Find(app.preferences.contentView,@"savePreset")];
    NSCAssert(app.presets[@"Web"] && !app.presets[@"Web"][@"overwrite"],@"Save failed");
    app.settings[@"quality"]=@80;
    app.settings[@"overwrite"]=@NO;
    [app settingsView];
    NSPopUpButton *presets=Find(app.preferences.contentView,@"presets");
    [presets selectItemWithTitle:@"Web"]; [app setting:presets];
    NSCAssert([app.settings[@"quality"] integerValue]==67 && ![app.settings[@"overwrite"] boolValue],@"Preset failed");
    Tiny *loaded=[Tiny new];
    NSCAssert([loaded.selectedPreset isEqual:@"Web"] && [loaded.settings[@"theme"] isEqual:@"blood"],@"Persistence failed");
    [app.window displayIfNeeded]; [app.preferences displayIfNeeded];
    Capture(app.window.contentView,NSMakeRect(0,612,760,68),@"toolbar.png");
    Capture(app.window.contentView,NSMakeRect(180,170,400,275),@"drop.png");
    Capture(app.preferences.contentView,NSMakeRect(0,0,760,340),@"presets.png");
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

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
void TestUI(Tiny *app) {
    NSCAssert(NSProcessInfo.processInfo.environment[@"TINY_ASSETS_DATA"],@"Need temporary profile");
    NSApp.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    app.settings[@"language"]=@"vi";
    app.settings[@"theme"]=@"classic";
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
    Capture(app.window.contentView,NSMakeRect(0,612,760,68),@"classic-toolbar.png");
    Capture(app.window.contentView,NSMakeRect(180,170,400,275),@"classic-drop.png");
    Capture(app.preferences.contentView,NSMakeRect(0,0,760,340),@"classic-settings.png");
    NSImage *classic=Mascot(app.settings);
    NSCAssert(classic && app.tray.button.image,@"Classic mascot missing");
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
    NSPopUpButton *themes=Find(app.preferences.contentView,@"theme");
    NSCAssert(themes.numberOfItems==2,@"Missing theme");
    [themes selectItemAtIndex:1]; [app setting:themes];
    NSCAssert([app.settings[@"theme"] isEqual:@"blood"],@"Theme failed");
    [app.tray.button.window.contentView layoutSubtreeIfNeeded];
    CGFloat width=NSWidth(app.tray.button.frame);
    printf("Menu bar button %.1f pt, bar %.1f pt\n",width,NSStatusBar.systemStatusBar.thickness);
    NSCAssert(width>0 && width<=NSStatusBar.systemStatusBar.thickness+12,@"Menu bar item too wide");
    NSCAssert(Mascot(app.settings) && classic!=Mascot(app.settings),@"Blood mascot missing");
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

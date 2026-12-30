#import "app.h"
#import <QuartzCore/QuartzCore.h>

const CGFloat TABodySize = 15;

NSColor *Hex(unsigned rgb) {
    return [NSColor colorWithSRGBRed:(rgb>>16)/255. green:((rgb>>8)&255)/255. blue:(rgb&255)/255. alpha:1];
}
NSImage *Mascot(NSDictionary *settings) {
    NSString *asset=[settings[@"theme"] isEqual:@"blood"] ? @"dino-blood" : @"dino";
    return [NSImage imageNamed:asset];
}
NSColor *Token(NSString *key) {
    static NSDictionary *palettes[2];
    int index=[[(Tiny *)NSApp.delegate settings][@"theme"] isEqual:@"blood"] ? 1 : 0;
    if (!palettes[index]) {
        uint8_t data[512];
        size_t length=ta_palette(index,data,sizeof data);
        palettes[index]=[NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:data length:length] options:0 error:nil];
    }
    return Hex([palettes[index][key] unsignedIntValue]);
}
NSButton *Button(NSString *title, NSString *action, id target) {
    NSButton *b=[NSButton buttonWithTitle:title target:target action:@selector(action:)];
    b.identifier=action;
    b.font=[NSFont systemFontOfSize:TABodySize];
    [b sizeToFit];
    return b;
}
NSTextField *Label(NSString *text, CGFloat size, BOOL bold) {
    NSTextField *label=[NSTextField labelWithString:text?:@""];
    label.font=[NSFont systemFontOfSize:size weight:bold?NSFontWeightSemibold:NSFontWeightRegular];
    label.lineBreakMode=NSLineBreakByTruncatingTail;
    [label sizeToFit];
    return label;
}
static void Place(NSView *parent,NSView *view,CGFloat x,CGFloat y,CGFloat w,CGFloat h) {
    view.frame=NSMakeRect(x,y,w,h);
    [parent addSubview:view];
}
// Match the 48-unit download path used by the original drop zone.
@interface DropMark : NSView
@property NSColor *ink;
@end
@implementation DropMark
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *line=[NSBezierPath bezierPath];
    [line moveToPoint:NSMakePoint(24,5)];
    [line lineToPoint:NSMakePoint(24,29)];
    [line moveToPoint:NSMakePoint(16,21)];
    [line lineToPoint:NSMakePoint(24,29)];
    [line lineToPoint:NSMakePoint(32,21)];
    [line moveToPoint:NSMakePoint(9,28)];
    [line appendBezierPathWithArcFromPoint:NSMakePoint(9,42) toPoint:NSMakePoint(13,42) radius:4];
    [line appendBezierPathWithArcFromPoint:NSMakePoint(39,42) toPoint:NSMakePoint(39,38) radius:4];
    [line lineToPoint:NSMakePoint(39,28)];
    NSAffineTransform *transform=[NSAffineTransform transform];
    [transform translateXBy:12 yBy:12];
    [transform scaleBy:2./3.];
    [line transformUsingAffineTransform:transform];
    line.lineWidth=2.2*2/3;
    line.lineCapStyle=NSLineCapStyleRound;
    line.lineJoinStyle=NSLineJoinStyleRound;
    [self.ink setStroke]; [line stroke];
}
@end

@interface Rows:NSView
@end
@implementation Rows
- (BOOL)isFlipped { return YES; }
@end

@implementation DropView
- (void)acceptDrop:(NSPasteboard *)board {
    NSArray *urls=[board readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
    [(Tiny *)NSApp.delegate enqueue:[urls valueForKey:@"path"] watch:NO];
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    NSTextField *prompt=(id)[self viewWithTag:701];
    prompt.stringValue=Tr(@"drop.active");
    self.layer.borderWidth=3;
    self.layer.borderColor=NSColor.controlAccentColor.CGColor;
    return NSDragOperationCopy;
}
- (void)draggingExited:(id<NSDraggingInfo>)sender { self.layer.borderWidth=0; [(NSTextField *)[self viewWithTag:701] setStringValue:Tr(@"drop.prompt")]; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    [self draggingExited:sender];
    [self acceptDrop:sender.draggingPasteboard]; return YES;
}
@end

@implementation Tiny (Views)
- (void)choose:(NSString *)kind {
    NSOpenPanel *panel=NSOpenPanel.openPanel;
    BOOL images=[kind isEqual:@"files"];
    panel.canChooseDirectories=YES;
    panel.canChooseFiles=images;
    panel.allowsMultipleSelection=images;
    if ([panel runModal]!=NSModalResponseOK) return;
    if (images) { [self enqueue:[panel.URLs valueForKey:@"path"] watch:NO]; return; }
    self.settings[kind]=panel.URL.path;
    if ([kind isEqual:@"watchPath"]) [self watch:YES];
    else { self.settings[@"overwrite"]=@NO; [self changed]; }
}
- (void)action:(id)sender {
    NSString *key=[sender identifier];
    if ([key isEqual:@"open"]) { [self show]; return; }
    if ([key isEqual:@"files"]) { [self choose:key]; return; }
    if ([key isEqual:@"help"]) {
        NSAlert *alert=[NSAlert new];
        alert.messageText=Tr(@"help.message"); alert.informativeText=Tr(@"help.detail");
        [alert addButtonWithTitle:Tr(@"common.close")]; [alert runModal]; return;
    }
    if ([key isEqual:@"folder"]) { [self choose:@"watchPath"]; return; }
    if ([key isEqual:@"watch"]) {
        if ([self.settings[@"watchEnabled"] boolValue]) [self watch:NO];
        else [self choose:@"watchPath"];
        return;
    }
    if ([key isEqual:@"settings"] || [key isEqual:@"automation"]) {
        if (!self.preferences) {
            self.preferences=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,760,610)
                styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable
                backing:NSBackingStoreBuffered defer:NO];
            self.preferences.releasedWhenClosed=NO;
            self.preferences.delegate=self;
            [self.preferences center];
        }
        if ([key isEqual:@"automation"]) self.pane=key;
        [self settingsView]; [self.preferences makeKeyAndOrderFront:nil]; [NSApp activateIgnoringOtherApps:YES];
        return;
    }
    if ([key isEqual:@"dismiss"]) { self.notice=nil; [self render]; return; }
    if ([key isEqual:@"retryAll"]) {
        for (NSDictionary *j in self.queue[@"jobs"]) if ([j[@"state"] isEqual:@"failed"])
            [self dispatch:@"retry" values:@{@"id":j[@"id"]}];
    } else {
        NSArray *parts=[key componentsSeparatedByString:@":"];
        if ([parts.firstObject isEqual:@"reveal"]) {
            for (NSDictionary *j in self.queue[@"jobs"]) if ([j[@"id"] isEqual:parts.lastObject]) {
                NSString *path=[j[@"result"] isKindOfClass:NSDictionary.class]?j[@"result"][@"outputPath"]:j[@"source"];
                [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:path]]];
            }
            return;
        }
        [self dispatch:parts.firstObject values:parts.count>1?@{@"id":parts.lastObject}:@{}];
    }
    [self pump];
}
- (void)menu {
    if (self.testing) return;
    NSMenu *menu=[NSMenu new], *appMenu=[NSMenu new];
    [menu addItemWithTitle:@"Tiny Assets" action:nil keyEquivalent:@""].submenu=appMenu;
    NSMenu *file=[NSMenu new], *trayMenu=[NSMenu new];
    [menu addItemWithTitle:Tr(@"app.file") action:nil keyEquivalent:@""].submenu=file;
    [appMenu addItemWithTitle:@"Tiny Assets" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    for (NSArray *item in @[@[@"app.open",@"open",@""],@[@"app.addImages",@"files",@"o"],
        @[@"app.watchFolder",@"folder",@""],@[@"app.stopWatch",@"watch",@""],@[@"app.settings",@"settings",@","]]) {
        if ([item[1] isEqual:@"watch"] && ![self.settings[@"watchEnabled"] boolValue]) continue;
        NSMenuItem *entry=[trayMenu addItemWithTitle:Tr(item[0]) action:@selector(action:) keyEquivalent:item[2]];
        entry.target=self; entry.identifier=item[1];
        if ([item[1] isEqual:@"settings"]) [appMenu addItem:[entry copy]];
        else if (![item[1] isEqual:@"open"]) [file addItem:[entry copy]];
    }
    [file addItemWithTitle:Tr(@"common.close") action:@selector(performClose:) keyEquivalent:@"w"];
    [appMenu addItem:NSMenuItem.separatorItem];
    [appMenu addItemWithTitle:Tr(@"app.hide") action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItemWithTitle:Tr(@"app.quit") action:@selector(terminate:) keyEquivalent:@"q"];
    [trayMenu addItem:[appMenu.itemArray.lastObject copy]];
    NSMenu *edit=[NSMenu new];
    [menu addItemWithTitle:Tr(@"app.edit") action:nil keyEquivalent:@""].submenu=edit;
    for (NSArray *e in @[@[@"Cut",@"cut:",@"x"],@[@"Copy",@"copy:",@"c"],@[@"Paste",@"paste:",@"v"],@[@"Select All",@"selectAll:",@"a"]])
        [edit addItemWithTitle:Tr(e[0]) action:NSSelectorFromString(e[1]) keyEquivalent:e[2]];
    NSMenu *help=[NSMenu new];
    [menu addItemWithTitle:Tr(@"app.help") action:nil keyEquivalent:@""].submenu=help;
    NSMenuItem *entry=[help addItemWithTitle:Tr(@"help.title") action:@selector(action:) keyEquivalent:@""];
    entry.identifier=@"help"; entry.target=self;
    NSApp.mainMenu=menu;
    if (!self.tray) self.tray=[NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSImage *image=Mascot(self.settings);
    // AppKit measures the image as soon as it is assigned to the status item.
    NSImage *icon=[image copy];
    icon.size=NSMakeSize(19,19);
    self.tray.button.imagePosition=NSImageOnly;
    self.tray.button.image=icon;
    self.tray.menu=trayMenu;
    NSApp.applicationIconImage=[self.settings[@"theme"] isEqual:@"blood"] ? image : nil;
}
- (void)windowWillClose:(NSNotification *)note {
    if (note.object==self.preferences) {
        [self.preferences makeFirstResponder:nil];
        self.preferences=nil;
        [self.secrets removeAllObjects];
    }
}
- (void)windowDidResize:(NSNotification *)note {
    if (note.object==self.window) [self render];
    else if (note.object==self.preferences) [self settingsView];
}
- (void)cancelOperation:(id)sender { [NSApp.keyWindow performClose:nil]; }
- (void)render {
    if (!self.window) {
        self.window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,760,680)
            styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable|NSWindowStyleMaskFullSizeContentView
            backing:NSBackingStoreBuffered defer:NO];
        self.window.releasedWhenClosed=NO;
        self.window.minSize=NSMakeSize(680,560);
        self.window.title=@"Tiny Assets";
        self.window.titleVisibility=NSWindowTitleHidden;
        self.window.titlebarAppearsTransparent=YES;
        self.window.movableByWindowBackground=YES;
        self.window.opaque=NO; self.window.backgroundColor=NSColor.clearColor;
        self.window.contentView=[[DropView alloc] initWithFrame:self.window.contentView.bounds];
        [self.window.contentView registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
        [self.window center]; self.window.delegate=self;
    }
    DropView *root=(DropView *)self.window.contentView;
    CGFloat w=root.bounds.size.width,h=root.bounds.size.height;

    BOOL glass=[self.settings[@"glassEnabled"] boolValue] && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    root.material=NSVisualEffectMaterialUnderWindowBackground;
    root.blendingMode=NSVisualEffectBlendingModeBehindWindow;
    root.state=glass?NSVisualEffectStateActive:NSVisualEffectStateInactive;
    NSColor *base=Token(@"base"), *accent=Token(@"accent");
    CGFloat opacity=glass?[self.settings[@"glassOpacity"] doubleValue]/100:1;
    NSArray *jobs=self.queue[@"jobs"];
    CGFloat offset=0;
    for (NSView *view in root.subviews) {
        NSScrollView *old=[view.subviews.lastObject isKindOfClass:NSScrollView.class] ? (NSScrollView *)view.subviews.lastObject : nil;
        if (old) offset=old.contentView.bounds.origin.y;
    }
    root.subviews=@[];
    NSView *bg=[NSView new];
    CAGradientLayer *gradient=[CAGradientLayer layer];
    gradient.colors=@[(id)base.CGColor,(id)Token(@"middle").CGColor,(id)Token(@"end").CGColor];
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast || [self.settings[@"backgroundStyle"] isEqual:@"solid"]) gradient.colors=@[(id)base.CGColor,(id)base.CGColor];
    gradient.startPoint=CGPointMake(.15,0); gradient.endPoint=CGPointMake(.85,1);
    gradient.opacity=opacity; bg.layer=gradient; bg.wantsLayer=YES; Place(root,bg,0,0,w,h);
    NSView *bar=[NSView new]; bar.wantsLayer=YES; bar.layer.backgroundColor=[base colorWithAlphaComponent:glass?.65:1].CGColor;
    bar.layer.shadowOpacity=.26; bar.layer.shadowRadius=2; bar.layer.shadowOffset=CGSizeMake(0,-2);
    Place(root,bar,0,h-52,w,52);
    Place(bar,[NSImageView imageViewWithImage:Mascot(self.settings)],82,12,28,28);
    NSTextField *title=Label(@"Tiny Assets",20,YES); title.font=[NSFont boldSystemFontOfSize:19]; title.textColor=NSColor.whiteColor; Place(bar,title,116,11,176,27);
    CGFloat x=w-16;
    for (NSArray *item in @[@[@"settings",@"gearshape",@"app.settings"],@[@"automation",@"folder", [self.settings[@"watchEnabled"] boolValue]?@"watch.active":@"watch.inactive"],@[@"files",@"plus",@"app.addImages"]]) {
        if ([item[0] isEqual:@"automation"] && ![self.settings[@"watchEnabled"] boolValue]) continue;
        if (!jobs.count && [item[0] isEqual:@"files"]) continue;
        NSButton *b=Button([item[0] isEqual:@"automation"]?Tr(item[2]):@"",item[0],self);
        b.image=[NSImage imageWithSystemSymbolName:item[1] accessibilityDescription:Tr(item[2])];
        b.imagePosition=b.title.length?NSImageLeft:NSImageOnly;
        b.bordered=NO; b.contentTintColor=NSColor.whiteColor; b.toolTip=Tr(item[2]); [b sizeToFit];
        CGFloat width=MAX(32,b.frame.size.width+14);
        x-=width; Place(bar,b,x,9,width,34); x-=8;
    }
    CGFloat bottom=jobs.count?68:16;
    NSView *card=[NSView new]; card.wantsLayer=YES; card.layer.cornerRadius=12;
    BOOL dark=[[NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua,NSAppearanceNameAqua]] isEqual:NSAppearanceNameDarkAqua];
    card.layer.backgroundColor=[(dark?Token(@"canvas"):Hex(0xfaf9f6)) colorWithAlphaComponent:glass?.93:1].CGColor;
    Place(root,card,16,bottom,w-32,h-bottom-68);
    CGFloat cw=card.bounds.size.width,ch=card.bounds.size.height;
    if (!jobs.count) {
        DropMark *arrow=[DropMark new];
        arrow.ink=dark?Token(@"tint"):accent;
        arrow.wantsLayer=YES; arrow.layer.cornerRadius=28;
        arrow.layer.backgroundColor=(dark?Token(@"middle"):Token(@"tint")).CGColor;
        Place(card,arrow,cw/2-28,ch/2+24,56,56);
        NSTextField *prompt=Label(Tr(@"drop.prompt"),24,YES); prompt.font=[NSFont systemFontOfSize:24 weight:NSFontWeightHeavy]; if (dark) prompt.textColor=Hex(0xf2f0eb); prompt.tag=701; prompt.alignment=NSTextAlignmentCenter;
        Place(card,prompt,12,ch/2-27,cw-24,32);
        NSButton *choose=Button([Tr(@"app.addImages") stringByAppendingString:@"  ⌘O"],@"files",self);
        choose.bordered=NO; choose.wantsLayer=YES;
        choose.layer.cornerRadius=18; choose.layer.backgroundColor=(dark?Token(@"primary"):accent).CGColor;
        choose.contentTintColor=dark?Token(@"base"):NSColor.whiteColor; choose.font=[NSFont systemFontOfSize:TABodySize weight:NSFontWeightSemibold];
        CGFloat buttonWidth=MAX(154,ceil(choose.intrinsicContentSize.width)+20);
        Place(card,choose,(cw-buttonWidth)/2,ch/2-80,buttonWidth,36);
        if ([self.settings[@"overwrite"] boolValue]) {
            NSTextField *warn=Label(Tr(@"settings.overwriteWarning"),TABodySize,YES); warn.textColor=NSColor.systemRedColor; warn.alignment=NSTextAlignmentCenter;
            Place(card,warn,10,ch/2+100,cw-20,26);
        }
    } else [self rows:card offset:offset];
    if (self.notice.length) Place(root,Button([self.notice stringByAppendingString:@"  ×"],@"dismiss",self),32,bottom+8,w-64,32);
    if (!self.testing) {
        NSMutableDictionary *state=[self.queue mutableCopy];
        state[@"notice"]=self.notice;
        TASetCorner(self.settings,state,TALocale(),self.window,^(NSArray *paths){ [self enqueue:paths watch:NO]; },^{ [self show]; });
    }
    if ([self.pane isEqual:@"history"] && self.preferences.visible) [self settingsView];
}
- (void)rows:(NSView *)card offset:(CGFloat)offset {
    NSArray *jobs=self.queue[@"jobs"];
    CGFloat w=card.bounds.size.width,h=card.bounds.size.height;
    NSData *data=[NSJSONSerialization dataWithJSONObject:self.queue options:0 error:nil];
    uint8_t out[512];
    size_t n=ta_summary(data.bytes,data.length,out,sizeof out);
    if (!n) return;
    NSDictionary *stats=[NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:out length:n] options:0 error:nil];
    Place(card,Label([NSString stringWithFormat:@"%@   %lu",Tr(@"queue.heading"),jobs.count],18,YES),18,h-47,250,30);
    Place(card,Button(Tr(@"queue.clear"),@"clear",self),w-185,h-48,170,32);
    if ([stats[@"failed"] integerValue]) Place(card,Button(Tr(@"queue.retryAll"),@"retryAll",self),w-355,h-48,165,32);
    NSScrollView *list=[NSScrollView new]; list.hasVerticalScroller=YES; list.drawsBackground=NO;
    Place(card,list,16,12,w-32,h-74);
    CGFloat width=list.contentSize.width;
    Rows *rows=[[Rows alloc] initWithFrame:NSMakeRect(0,0,width,MAX(50*jobs.count,list.contentSize.height))];
    list.documentView=rows;
    CGFloat y=0;
    for (NSDictionary *job in jobs) {
        NSDictionary *result=[job[@"result"] isKindOfClass:NSDictionary.class]?job[@"result"]:nil;
        NSString *state=job[@"state"];
        BOOL failed=[state isEqual:@"failed"],busy=[state isEqual:@"processing"];
        NSTextField *name=Label(job[@"name"],TABodySize,YES); name.toolTip=job[@"source"];
        Place(rows,name,8,y+3,width-312,21);
        NSString *detail=failed?Tr(job[@"error"]):busy?Tr([job[@"phase"] isEqual:@"uploading"]?@"s3.uploading":@"app.processing"):Tr(@"queue.queued");
        if (result && !busy && !failed) detail=[result[@"skipped"] boolValue]?Tr(@"queue.noReduction"):
            [NSString stringWithFormat:@"%@ → %@%@",TASize([job[@"originalBytes"] longLongValue]),TASize([result[@"outputBytes"] longLongValue]),result[@"remoteLocation"]?@" · S3":@""];
        NSTextField *sub=Label(detail,12,NO); sub.toolTip=result[@"remoteLocation"]?:detail;
        sub.textColor=failed?NSColor.systemRedColor:NSColor.secondaryLabelColor;
        Place(rows,sub,8,y+24,width-(failed?312:222),20);
        if (!busy) {
            NSString *identifier=job[@"id"];
            if (failed) {
                NSButton *retry=Button(Tr(@"queue.retryShort"),[@"retry:" stringByAppendingString:identifier],self);
                retry.accessibilityLabel=[Tr(@"queue.retry") stringByReplacingOccurrencesOfString:@"{name}" withString:job[@"name"]];
                Place(rows,retry,width-300,y+8,90,32);
            }
            Place(rows,Button(Tr(@"queue.revealShort"),[@"reveal:" stringByAppendingString:identifier],self),width-210,y+8,174,32);
            NSButton *remove=Button(@"×",[@"remove:" stringByAppendingString:identifier],self); remove.toolTip=[Tr(@"queue.remove") stringByReplacingOccurrencesOfString:@"{name}" withString:job[@"name"]];
            Place(rows,remove,width-36,y+8,34,32);
        }
        y+=50;
    }
    [rows scrollPoint:NSMakePoint(0,offset)];
    long long original=[stats[@"original"] longLongValue],saved=[stats[@"saved"] longLongValue];
    NSString *summary=Tr(@"queue.ready");
    if ([stats[@"completed"] integerValue]) {
        NSString *percent=[NSString stringWithFormat:@"%.1f",original?100.*saved/original:0];
        NSString *count=[stats[@"completed"] stringValue];
        NSString *key=[count isEqual:@"1"]?@"queue.completed_one":@"queue.completed";
        NSString *detail=[[Tr(key) stringByReplacingOccurrencesOfString:@"{count}" withString:count] stringByReplacingOccurrencesOfString:@"{percent}" withString:percent];
        summary=[NSString stringWithFormat:@"%@   ·   %@",[Tr(@"queue.saved") stringByReplacingOccurrencesOfString:@"{size}" withString:TASize(saved)],detail];
    } else if ([stats[@"active"] boolValue]) summary=Tr(@"app.processing");
    NSTextField *total=Label(summary,TABodySize,YES);
    total.textColor=NSColor.whiteColor; Place(self.window.contentView,total,24,19,w-220,24);
    if ([stats[@"active"] boolValue] || [stats[@"pending"] integerValue]) {
        BOOL paused=[self.queue[@"paused"] boolValue];
        NSString *resume=[Tr(@"queue.compress") stringByReplacingOccurrencesOfString:@"{count}" withString:[stats[@"pending"] stringValue]];
        BOOL waiting=paused && [stats[@"active"] boolValue];
        NSButton *button=Button(waiting?Tr(@"queue.pausing"):paused?resume:Tr(@"queue.pause"),paused?@"resume":@"pause",self);
        button.enabled=!waiting;
        Place(self.window.contentView,button,w-178,14,180,33);
    }
}
@end

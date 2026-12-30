#import "app.h"

NSFont *TAFont(CGFloat size, NSFontWeight weight) {
    NSString *face = weight >= NSFontWeightSemibold ? @"JetBrainsMono-Bold" :
        weight >= NSFontWeightMedium ? @"JetBrainsMono-Medium" : @"JetBrainsMono-Regular";
    return [NSFont fontWithName:face size:size] ?: [NSFont monospacedSystemFontOfSize:size weight:weight];
}

NSColor *ComponentColor(NSString *key) {
    static NSDictionary *colors;
    if (!colors) {
        uint8_t data[512];
        size_t n = ta_component_palette(data,sizeof data);
        if (n > sizeof data) return NSColor.labelColor;
        colors = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:data length:n] options:0 error:nil];
    }
    return Hex([colors[key] unsignedIntValue]);
}

@interface TAForm : NSView
@end
@implementation TAForm
- (BOOL)isFlipped { return YES; }
- (void)cancelOperation:(id)sender { [self.window performClose:sender]; }
@end

// A single native hit target keeps keyboard and VoiceOver activation on the whole row.
@interface TARowButton : NSButton
@property NSTrackingArea *hoverArea;
@property BOOL hovering, chosen;
@property NSColor *ink, *surface;
@property NSString *activity, *timeText;
@end

@implementation TARowButton
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverArea) [self removeTrackingArea:self.hoverArea];
    self.hoverArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:self.hoverArea];
}
- (void)mouseEntered:(NSEvent *)event { self.hovering = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { self.hovering = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    BOOL tab = !self.timeText;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    NSUInteger fill = ta_row_fill(self.chosen,self.highlighted ? 2 : self.hovering ? 1 : 0,tab ? 3 : 1);
    NSColor *ink = self.ink;
    NSColor *muted = ComponentColor(@"muted");
    NSColor *background = self.surface;
    if (fill) background = ComponentColor(@[@"",@"raised",@"hover",@"selected"][fill]);
    [background setFill];
    if (tab) [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:TAControlRadius yRadius:TAControlRadius] fill];
    else NSRectFill(self.bounds);
    if (!tab) {
        [ComponentColor(@"line") setFill];
        NSRectFill(NSMakeRect(0,0,w,1));
    }
    NSImage *icon = self.image;
    CGFloat side = tab ? 16 : 11;
    NSRect box = NSMakeRect(10,(h-side)/2,side,side);
    [NSGraphicsContext saveGraphicsState];
    CGContextRef context = NSGraphicsContext.currentContext.CGContext;
    CGContextBeginTransparencyLayer(context,NULL);
    [icon drawInRect:box fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1 respectFlipped:YES hints:nil];
    [(tab && self.chosen ? ComponentColor(@"ink") : muted) setFill];
    NSRectFillUsingOperation(box, NSCompositingOperationSourceIn);
    CGContextEndTransparencyLayer(context);
    [NSGraphicsContext restoreGraphicsState];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingMiddle;
    CGFloat start = 36, end = w-8;
    if (!tab) {
        double cols[3];
        if (!ta_table(w,cols,3)) return;
        start = cols[0];
        end = cols[1]-10;
        style.alignment = NSTextAlignmentRight;
        [self.timeText drawInRect:NSMakeRect(cols[2],(h-16)/2,w-cols[2]-12,18) withAttributes:@{
            NSFontAttributeName:TAFont(11,NSFontWeightRegular),
            NSForegroundColorAttributeName:muted,NSParagraphStyleAttributeName:style}];
        style.alignment = NSTextAlignmentLeft;
        style.lineBreakMode = NSLineBreakByTruncatingTail;
        if (self.activity.length) {
            [self.contentTintColor setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cols[1],h/2-3,6,6)] fill];
            [self.activity drawInRect:NSMakeRect(cols[1]+13,(h-18)/2,cols[2]-cols[1]-20,20) withAttributes:@{
                NSFontAttributeName:TAFont(13,NSFontWeightRegular),NSParagraphStyleAttributeName:style,
                NSForegroundColorAttributeName:ink}];
        } else end = cols[2]-8;
        style.lineBreakMode = NSLineBreakByTruncatingMiddle;
    }
    [self.title drawInRect:NSMakeRect(start,(h-21)/2,end-start,23) withAttributes:@{
        NSFontAttributeName:self.font, NSForegroundColorAttributeName:ink, NSParagraphStyleAttributeName:style}];
}
@end

static TARowButton *rowButton(Tiny *app, NSString *title, NSString *key, NSString *symbol, BOOL chosen, NSColor *ink, NSColor *surface) {
    TARowButton *row = [TARowButton buttonWithTitle:title target:app action:@selector(setting:)];
    row.identifier = key;
    row.bordered = NO;
    row.chosen = chosen;
    row.ink = ink;
    row.surface = surface;
    row.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    row.font = TAFont(TABodySize,chosen ? NSFontWeightSemibold : NSFontWeightMedium);
    return row;
}

static NSButton *settingButton(Tiny *app, NSString *title, NSString *key) {
    NSButton *button = Button(title, key, app);
    button.identifier = key;
    button.action = @selector(setting:);
    return button;
}

static void place(NSView *host, NSView *item, CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    item.frame = NSMakeRect(x,y,width,height);
    [host addSubview:item];
}

static NSView *plate(NSView *parent, NSRect frame, CGFloat radius, NSColor *fill) {
    NSView *view = [[NSView alloc] initWithFrame:frame];
    view.wantsLayer = YES;
    view.layer.backgroundColor = fill.CGColor;
    view.layer.cornerRadius = radius;
    [parent addSubview:view];
    return view;
}

static void heading(NSView *form, NSString *text, CGFloat y, NSColor *color) {
    NSTextField *label = Label(text,16,YES);
    label.font = TAFont(16,NSFontWeightBold);
    label.textColor = color;
    place(form,label,38,y+18,form.bounds.size.width-80,22);
}

// Keep the AppKit menu, keyboard navigation and accessibility on the real control.
@interface TAFormatPopup : NSPopUpButton
@end
@implementation TAFormatPopup
- (void)drawRect:(NSRect)dirty {
    NSRect rect = NSInsetRect(self.bounds,.5,.5);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:TAControlRadius yRadius:TAControlRadius];
    [ComponentColor(self.highlighted ? @"hover" : @"raised") setFill];
    [path fill];
    [(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? NSColor.labelColor :
        ComponentColor(@"line")) setStroke];
    [path stroke];
    NSColor *ink = self.enabled ? ComponentColor(@"ink") : NSColor.disabledControlTextColor;
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *attrs = @{NSFontAttributeName:self.font, NSForegroundColorAttributeName:ink, NSParagraphStyleAttributeName:style};
    CGFloat center = NSMidY(rect);
    [self.titleOfSelectedItem drawInRect:NSMakeRect(11,center-9,NSWidth(rect)-38,20) withAttributes:attrs];
    CGFloat x = NSMaxX(rect)-15;
    NSBezierPath *chevron = [NSBezierPath bezierPath];
    [chevron moveToPoint:NSMakePoint(x-4,center-2)];
    [chevron lineToPoint:NSMakePoint(x,center+2)];
    [chevron lineToPoint:NSMakePoint(x+4,center-2)];
    chevron.lineWidth = 1.5;
    chevron.lineCapStyle = NSLineCapStyleRound;
    [ComponentColor(@"muted") setStroke];
    [chevron stroke];
}
@end

// The checkbox cell owns state, keyboard toggling and accessibility.
@interface TABloodSwitch : NSButton
@end
@implementation TABloodSwitch
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    NSRect track = NSMakeRect(NSMidX(self.bounds)-18,NSMidY(self.bounds)-10,36,20);
    [ComponentColor(on ? @"primary" : @"raised") setFill];
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(track,.5,.5) xRadius:9.5 yRadius:9.5];
    [shape fill];
    [(self.highlighted || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ?
        ComponentColor(@"ink") : ComponentColor(on ? @"accent" : @"line")) setStroke];
    [shape stroke];
    [(self.enabled ? ComponentColor(on ? @"ink" : @"muted") : NSColor.disabledControlTextColor) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMinX(track)+(on ? 19 : 3),NSMinY(track)+3,14,14)] fill];
}
@end

static BOOL confirm(NSString *prompt, NSString *action) {
    NSAlert *alert = [NSAlert new];
    alert.messageText = Tr(prompt);
    [alert addButtonWithTitle:Tr(@"common.cancel")];
    [alert addButtonWithTitle:Tr(action)];
    return alert.runModal == NSAlertSecondButtonReturn;
}

static NSString *eventTime(id value, BOOL compact) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSISO8601DateFormatter *formatter = [NSISO8601DateFormatter new];
    formatter.formatOptions |= NSISO8601DateFormatWithFractionalSeconds;
    NSDate *date = [formatter dateFromString:value] ?: [[NSISO8601DateFormatter new] dateFromString:value];
    return date ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterShortStyle timeStyle:compact ? NSDateFormatterShortStyle : NSDateFormatterMediumStyle] : value;
}

static NSString *stamp(id value) { return eventTime(value,NO); }

static CGFloat detail(NSView *host, NSString *text, CGFloat y, BOOL secondary) {
    NSTextField *field = [NSTextField wrappingLabelWithString:text];
    field.selectable = YES;
    field.font = TAFont(secondary ? 12 : TABodySize,secondary ? NSFontWeightRegular : NSFontWeightSemibold);
    field.textColor = secondary ? NSColor.secondaryLabelColor : NSColor.labelColor;
    CGFloat width = host.bounds.size.width-48;
    field.preferredMaxLayoutWidth = width;
    CGFloat height = ceil([field.cell cellSizeForBounds:NSMakeRect(0,0,width,CGFLOAT_MAX)].height)+4;
    place(host,field,24,y,width,height);
    field.autoresizingMask = NSViewWidthSizable;
    return y+height+4;
}

static CGFloat historyField(NSView *panel, NSString *key, NSString *value, CGFloat y) {
    NSTextField *label = Label(Tr(key),13,NO);
    label.textColor = NSColor.secondaryLabelColor;
    place(panel,label,34,y,104,20);
    NSTextField *field = [NSTextField wrappingLabelWithString:value];
    field.font = TAFont(13,NSFontWeightRegular);
    field.selectable = YES;
    CGFloat width = NSWidth(panel.bounds)-156;
    field.preferredMaxLayoutWidth = width;
    CGFloat height = ceil([field.cell cellSizeForBounds:NSMakeRect(0,0,width,CGFLOAT_MAX)].height)+4;
    place(panel,field,138,y,width,height);
    return y+height+6;
}

static CGFloat diagnostics(NSView *form, NSDictionary *info, CGFloat y) {
    y = detail(form,Tr(@"notificationDiagnostics.heading"),y+8,NO);
    NSDictionary *state = info[@"settings"];
    if ([state isKindOfClass:NSDictionary.class]) {
        for (NSArray *pair in @[@[@"authorization",@"authorization",@"authorization"],@[@"alerts",@"alert",@"value"],
              @[@"alertStyle",@"alertStyle",@"style"],@[@"notificationCenter",@"notificationCenter",@"value"],@[@"sound",@"sound",@"value"]]) {
            NSString *label = Tr([@"notificationDiagnostics." stringByAppendingString:pair[0]]);
            NSString *value = Tr([NSString stringWithFormat:@"notificationDiagnostics.%@.%@",pair[2],state[pair[1]] ?: @"unknown"]);
            y = detail(form,[NSString stringWithFormat:@"%@   %@",label,value],y,YES);
        }
        y = detail(form,[NSString stringWithFormat:@"%@   %@",Tr(@"notificationDiagnostics.checkedAt"),stamp(info[@"checkedAt"])],y,YES);
    } else y = detail(form,Tr(@"notificationDiagnostics.loading"),y,YES);
    NSDictionary *identity = info[@"identity"];
    y = detail(form,[NSString stringWithFormat:@"%@   %@   %@",Tr(@"notificationDiagnostics.signing"),
        Tr([@"notificationDiagnostics.signing." stringByAppendingString:identity[@"mode"] ?: @"unknown"]),identity[@"appId"] ?: @""],y,YES);
    if ([identity[@"changedSinceLastRun"] isEqual:@YES]) y = detail(form,Tr(@"notificationDiagnostics.identityChanged"),y,YES);
    y = detail(form,Tr(@"notificationDiagnostics.bannerLimit"),y,YES);
    y = detail(form,Tr(@"notificationDiagnostics.events"),y+8,NO);
    for (NSDictionary *event in info[@"events"]) {
        y = detail(form,[NSString stringWithFormat:@"%@   %@   %@",stamp(event[@"timestamp"]),
            Tr([@"notificationDiagnostics.action." stringByAppendingString:event[@"action"]]), event[@"detail"] ?: @""],y,YES);
    }
    return y;
}

@implementation Tiny (Settings)

- (void)setupSettingsToolbar {
    self.pastPanes = [NSMutableArray array];
    self.futurePanes = [NSMutableArray array];
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"settings.navigation"];
    toolbar.delegate = self;
    toolbar.displayMode = NSToolbarDisplayModeIconOnly;
    self.preferences.toolbarStyle = NSWindowToolbarStyleUnified;
    self.preferences.titleVisibility = NSWindowTitleHidden;
    self.preferences.toolbar = toolbar;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return @[@"settings.sidebar",@"settings.heading",@"settings.back",@"settings.forward",NSToolbarFlexibleSpaceItemIdentifier];
}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarDefaultItemIdentifiers:toolbar];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)key willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:key];
    item.autovalidates = NO;
    item.bordered = NO;
    item.label = Tr(key);
    if ([key isEqual:@"settings.heading"]) {
        item.view = Label(item.label,14,YES);
    } else {
        NSString *symbol = [key isEqual:@"settings.sidebar"] ? @"sidebar.left" : [key isEqual:@"settings.back"] ? @"arrow.left" : @"arrow.right";
        item.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:item.label];
        item.toolTip = item.label;
        item.target = self;
        item.action = @selector(navigateSettings:);
    }
    return item;
}

- (void)visitPane:(NSString *)pane {
    if ([self.pane isEqual:pane]) return;
    [self.preferences makeFirstResponder:nil];
    [self.secrets removeAllObjects];
    if (self.pane) [self.pastPanes addObject:self.pane];
    [self.futurePanes removeAllObjects];
    self.pane = pane;
}

- (void)navigateSettings:(NSToolbarItem *)item {
    [self.preferences makeFirstResponder:nil];
    if ([item.itemIdentifier isEqual:@"settings.sidebar"]) {
        self.sidebarHidden = !self.sidebarHidden;
    } else {
        BOOL back = [item.itemIdentifier isEqual:@"settings.back"];
        NSMutableArray *from = back ? self.pastPanes : self.futurePanes;
        if (!from.count) return;
        [(back ? self.futurePanes : self.pastPanes) addObject:self.pane];
        [self.secrets removeAllObjects];
        self.pane = from.lastObject;
        [from removeLastObject];
    }
    [self settingsView];
}


- (void)settingsView {
    NSWindow *window = self.preferences;
    if (!window) return;
    window.contentMinSize = NSMakeSize(760,500);
    window.title = Tr(@"settings.heading");
    if (!self.pane) self.pane = @"images";
    NSView *old = window.contentView;
    NSScrollView *previous = [old.subviews.lastObject isKindOfClass:NSScrollView.class] ? (id)old.subviews.lastObject : nil;
    CGFloat offset = [old.identifier isEqual:self.pane] ? previous.contentView.bounds.origin.y : 0;
    BOOL editing = [old.identifier isEqual:self.pane] && [window.firstResponder isKindOfClass:NSTextView.class];
    for (NSToolbarItem *item in window.toolbar.items) {
        NSString *key = item.itemIdentifier;
        if (![key hasPrefix:@"settings."]) continue;
        item.label = Tr(key);
        if ([key isEqual:@"settings.heading"]) {
            [(NSTextField *)item.view setStringValue:item.label];
            [(NSTextField *)item.view sizeToFit];
        } else item.toolTip = item.label;
        if ([key isEqual:@"settings.back"]) item.enabled = self.pastPanes.count > 0;
        if ([key isEqual:@"settings.forward"]) item.enabled = self.futurePanes.count > 0;
    }
    NSSize size = old.bounds.size;
    TAForm *root = [[TAForm alloc] initWithFrame:NSMakeRect(0,0,size.width,size.height)];
    root.identifier = self.pane;
    root.wantsLayer = YES;
    BOOL images = [self.pane isEqual:@"images"];
    NSColor *surface = ComponentColor(@"surface");
    NSColor *accent = ComponentColor(@"accent");
    NSColor *canvas = ComponentColor(@"canvas");
    NSColor *ink = ComponentColor(@"ink");
    NSColor *hairline = ComponentColor(@"line");
    root.layer.backgroundColor = canvas.CGColor;
    CGFloat sidebarWidth = self.sidebarHidden ? 0 : 178;
    if (!self.sidebarHidden) {
        NSView *sidebar = plate(root,NSMakeRect(0,0,177,size.height),0,surface);
        sidebar.identifier = @"settings.sidebar";
        sidebar.autoresizingMask = NSViewHeightSizable;
        plate(root,NSMakeRect(177,0,1,size.height),0,hairline).autoresizingMask = NSViewHeightSizable;
    }
    uint8_t nav[1024];
    size_t length = ta_sidebar(nav,sizeof nav);
    if (length > sizeof nav) return;
    NSString *sidebar = [[NSString alloc] initWithBytes:nav length:length encoding:NSUTF8StringEncoding];
    NSString *pageTitle = nil;
    CGFloat top = 18;
    for (NSString *item in [sidebar componentsSeparatedByString:@"\n"]) {
        NSArray *parts = [item componentsSeparatedByString:@"|"];
        if (parts.count != 3) continue;
        BOOL selected = [self.pane isEqual:parts[0]];
        if (selected) pageTitle = Tr(parts[1]);
        if (self.sidebarHidden) continue;
        TARowButton *button = rowButton(self,Tr(parts[1]),[@"pane." stringByAppendingString:parts[0]],
            parts[2],selected,ink,surface);
        button.accessibilitySelected = selected;
        place(root,button,10,top,157,36);
        top += 44;
    }
    NSScrollView *scroll = [NSScrollView new];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    scroll.drawsBackground = NO;
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    place(root,scroll,sidebarWidth,0,size.width-sidebarWidth,size.height);
    CGFloat width = scroll.contentSize.width;
    TAForm *form = [[TAForm alloc] initWithFrame:NSMakeRect(0,0,width,0)];
    form.autoresizingMask = NSViewWidthSizable;
    CGFloat y = 20, x = MIN(222,width*.39), room = width-x-24;
    if (!pageTitle) return;
    NSView *card = nil;
    if (images) {
        y = 24;
        room = 224;
        x = width-40-room;
    } else {
        place(form,Label(pageTitle,22,YES),24,y,width-48,30);
        y += 42;
    }
    uint8_t buffer[16384];
    NSData *section=[self.pane dataUsingEncoding:NSUTF8StringEncoding];
    NSData *model=[NSJSONSerialization dataWithJSONObject:self.settings options:0 error:nil];
    uint64_t n = ta_form(section.bytes,section.length,model.bytes,model.length,buffer,sizeof buffer);
    if (!n || n>sizeof buffer) return;
    NSString *schema = [[NSString alloc] initWithBytes:buffer length:n encoding:NSUTF8StringEncoding];
    NSDictionary *s = self.settings;
    if ([self.pane isEqual:@"cloud"]) {
        y = detail(form,Tr(@"s3.disclosure"),y,YES);
        y = detail(form,Tr([[self.services command:@"hasS3Credentials" args:@{}] boolValue] ? @"s3.credentialsSaved" : @"s3.notConfigured"),y,NO)+6;
    }
    for (NSString *row in [schema componentsSeparatedByString:@"\n"]) {
        NSArray *parts = [row componentsSeparatedByString:@"|"];
        if (parts.count < 4) continue;
        NSString *kind = parts[1], *key = parts[2], *title = Tr(parts[3]);
        id value = s[key] == NSNull.null ? nil : s[key];
        BOOL disabled = [parts[0] hasPrefix:@"disabled"];
        NSColor *stroke = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? ink :
            ComponentColor(@"line");
        if ([kind isEqual:@"segments"]) {
            NSArray *choices = [parts[4] componentsSeparatedByString:@","];
            NSUInteger columns = width < 720 ? 2 : choices.count;
            CGFloat rowsHeight = 48 * ((choices.count+columns-1)/columns);
            NSView *group = plate(form,NSMakeRect(24,y,width-48,74+rowsHeight),TACardRadius,surface);
            group.layer.borderColor = stroke.CGColor;
            group.layer.borderWidth = 1;
            heading(form,title,y,ink);
            NSView *track = plate(form,NSMakeRect(40,y+50,width-80,rowsHeight+8),TACardRadius,canvas);
            track.layer.borderWidth = 1;
            track.layer.borderColor = stroke.CGColor;
            CGFloat cell = (width-88)/columns;
            for (NSUInteger i=0; i<choices.count; i++) {
                NSArray *pair=[choices[i] componentsSeparatedByString:@":"];
                BOOL fast = [pair[0] isEqual:@"speed"];
                CGFloat left = 44+cell*(i%columns), top = y+54+48*(i/columns);
                NSButton *button=settingButton(self,Tr(pair[1]),[@"quality." stringByAppendingString:pair[0]]);
                button.tag=fast ? 80 : [pair[0] integerValue];
                button.bordered=NO;
                BOOL active=fast == [s[@"speedPriority"] boolValue] && button.tag==[value integerValue];
                button.font=TAFont(TABodySize,active ? NSFontWeightSemibold : NSFontWeightMedium);
                button.cell.wraps=YES;
                if (active) {
                    NSView *selection = plate(form,NSMakeRect(left,top,cell,48),TAControlRadius,ComponentColor(@"selected"));
                    selection.layer.borderColor = [accent colorWithAlphaComponent:.5].CGColor;
                    selection.layer.borderWidth = 1;
                }
                button.contentTintColor=active ? ink : ComponentColor(@"muted");
                button.accessibilityValue=active?@YES:@NO;
                place(form,button,left+4,top,cell-8,48);
            }
            y+=90+rowsHeight;
            continue;
        }
        if (images && ([key isEqual:@"overwrite"] || [key isEqual:@"presets"] || [key isEqual:@"resizeEnabled"])) {
            if (card) {
                card.frame = NSMakeRect(24,NSMinY(card.frame),width-48,y-NSMinY(card.frame));
                y += 16;
            }
            card = plate(form,NSMakeRect(24,y,width-48,1),TACardRadius,surface);
            card.layer.borderColor = stroke.CGColor;
            card.layer.borderWidth = 1;
            if ([key isEqual:@"overwrite"]) {
                heading(form,Tr(@"settings.saveHeading"),y,ink);
                y+=50;
            } else y+=16;
        }
        NSControl *control = nil;
        CGFloat w = room;
        if ([kind isEqual:@"button"]) {
            NSButton *b = settingButton(self,title,key);
            [b sizeToFit];
            if ([key isEqual:@"clearHistory"]) {
                b.bordered = NO;
                b.font = TAFont(TABodySize,NSFontWeightMedium);
                b.image = [NSImage imageWithSystemSymbolName:@"trash" accessibilityDescription:nil];
                b.imagePosition = NSImageLeading;
                b.contentTintColor = ComponentColor(@"muted");
                [b sizeToFit];
                b.enabled = [self.queue[@"history"] count] > 0;
                place(form,b,width-36-NSWidth(b.frame),20,NSWidth(b.frame)+12,28);
                continue;
            }
            place(form,b,x,y,MIN(b.frame.size.width+12,room),28);
            y += 36;
            continue;
        }
        NSTextField *label = [NSTextField wrappingLabelWithString:title];
        label.font=TAFont(TABodySize,NSFontWeightRegular);
        label.textColor = disabled ? NSColor.disabledControlTextColor : ink;
        CGFloat inset = images ? 38 : 24;
        CGFloat labelWidth = x-inset-10;
        CGFloat labelHeight = ceil([label.cell cellSizeForBounds:NSMakeRect(0,0,labelWidth,CGFLOAT_MAX)].height);
        place(form,label,inset,y+MAX(0,floor((32-labelHeight)/2)),labelWidth,labelHeight+2);
        if ([kind isEqual:@"presets"]) {
            NSPopUpButton *popup = [TAFormatPopup new];
            [popup addItemWithTitle:Tr(@"preset.custom")];
            for (NSString *name in [self.presets.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
                [popup addItemWithTitle:name];
                popup.lastItem.representedObject = name;
                if ([name isEqual:self.selectedPreset]) [popup selectItem:popup.lastItem];
            }
            control = popup;
            y += 38;
            NSButton *save = settingButton(self,Tr(@"preset.save"),@"savePreset");
            NSButton *remove = settingButton(self,Tr(@"preset.delete"),@"deletePreset");
            remove.enabled = self.selectedPreset != nil;
            CGFloat half = MAX(room/2-4,MAX(save.intrinsicContentSize.width,remove.intrinsicContentSize.width));
            place(form,save,x+room-2*half-8,y,half,28);
            place(form,remove,x+room-half,y,half,28);
            y -= 38;
        } else if ([kind isEqual:@"choice"]) {
            NSPopUpButton *popup = [TAFormatPopup new];
            for (NSString *pair in [parts[4] componentsSeparatedByString:@","]) {
                NSArray *option = [pair componentsSeparatedByString:@":"];
                [popup addItemWithTitle:Tr(option[1])];
                popup.lastItem.representedObject = option[0];
                if ([option[0] isEqual:value]) [popup selectItem:popup.lastItem];
            }
            control = popup;
        } else if ([kind isEqual:@"toggle"]) {
            TABloodSwitch *toggle = [TABloodSwitch checkboxWithTitle:@"" target:self action:@selector(setting:)];
            toggle.state = [value boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
            control = toggle;
            w = 42;
        } else if ([kind isEqual:@"slider"]) {
            NSSlider *slider = [NSSlider sliderWithValue:[value doubleValue] minValue:20 maxValue:100 target:nil action:nil];
            slider.continuous = NO;
            slider.trackFillColor = accent;
            w -= 58;
            place(form,Label([NSString stringWithFormat:@"%@%%",value],TABodySize,NO),x+w+8,y+4,50,22);
            control = slider;
        } else if ([kind isEqual:@"folder"]) {
            NSButton *choose = settingButton(self,Tr(@"common.choose"),key);
            place(form,choose,x,y,130,28);
            if (value && [key isEqual:@"outputDirectory"]) place(form,settingButton(self,Tr(@"settings.reset"),@"resetFolder"),x+136,y,room-136,28);
            y += 32;
            NSTextField *path = Label(value ?: Tr([key isEqual:@"watchPath"] ? @"watch.unselected" : @"settings.sameFolder"),12,NO);
            path.textColor = NSColor.secondaryLabelColor;
            path.toolTip = value;
            path.selectable = YES;
            path.lineBreakMode = NSLineBreakByTruncatingMiddle;
            place(form,path,x,y,room,22);
            y += 30;
            continue;
        } else {
            BOOL hidden = [kind isEqual:@"secret"];
            NSTextField *field = hidden ? [NSSecureTextField new] : [NSTextField new];
            field.stringValue = hidden ? (self.secrets[key] ?: @"") : [value description] ?: @"";
            field.delegate = self;
            if ([kind isEqual:@"number"]) w = 104;
            NSView *input = plate(form,NSMakeRect(images ? width-40-w : x,y,w,32),TAControlRadius,ComponentColor(@"raised"));
            input.layer.borderColor = stroke.CGColor;
            input.layer.borderWidth = 1;
            field.bordered = NO;
            field.bezeled = NO;
            field.drawsBackground = NO;
            field.usesSingleLineMode = YES;
            control = field;
        }
        if ([key isEqual:@"s3Enabled"] && ![value boolValue]) {
            disabled = ![s[@"s3Bucket"] length] || ![s[@"s3Region"] length] ||
                ![[self.services command:@"hasS3Credentials" args:@{}] boolValue];
        }
        if ([control isKindOfClass:NSTextField.class] || [control isKindOfClass:NSPopUpButton.class])
            control.font = TAFont(TABodySize,NSFontWeightRegular);
        control.identifier = key;
        control.target = self;
        control.action = @selector(setting:);
        control.enabled = !disabled;
        control.accessibilityLabel = title;
        CGFloat cx = images ? width-40-w : x;
        if ([kind isEqual:@"toggle"]) {
            control.controlSize = NSControlSizeSmall;
            cx = width-(images ? 40 : 24)-w+5;
        }
        if ([control isKindOfClass:NSTextField.class]) place(form,control,cx+9,y+6,w-18,21);
        else place(form,control,cx,y,w,32);
        y += [kind isEqual:@"presets"] ? 80 : MAX(48,labelHeight+12);
        if ([key isEqual:@"overwrite"] && [value boolValue]) y = detail(form,Tr(@"settings.overwriteWarning"),y,YES);
    }
    if (card) card.frame = NSMakeRect(24,NSMinY(card.frame),width-48,y-NSMinY(card.frame));
    if ([self.pane isEqual:@"automation"]) y = diagnostics(form,[self.services command:@"getNotificationDiagnostics" args:@{}],y);
    if ([self.pane isEqual:@"history"]) {
        if (![self.queue[@"history"] count]) y = detail(form,Tr(@"history.empty"),y,YES);
        double cols[3] = {0};
        if ([self.queue[@"history"] count] && ta_table(width-48,cols,3)) {
            NSArray *keys = @[@"history.item",@"history.status",@"history.time"];
            for (NSUInteger i=0;i<3;i++) {
                NSTextField *header = Label(Tr(keys[i]),12,YES);
                header.textColor = ComponentColor(@"muted");
                if (i == 2) header.alignment = NSTextAlignmentRight;
                place(form,header,24+cols[i],y+6,(i == 2 ? width-60 : cols[i+1])-cols[i],18);
            }
            y += 32;
        }
        for (NSDictionary *event in self.queue[@"history"]) {
            NSString *action = Tr([@"history.action." stringByAppendingString:event[@"action"]]);
            NSString *source = [event[@"file"] isKindOfClass:NSString.class] ? event[@"file"] : nil;
            NSString *name = source.lastPathComponent;
            BOOL expanded = [self.expandedHistoryID isEqual:event[@"id"]];
            TARowButton *row = rowButton(self,name.length ? name : action,
                [@"history." stringByAppendingString:event[@"id"]],expanded ? @"chevron.down" : @"chevron.right",expanded,ink,surface);
            row.activity = name.length ? ([event[@"action"] isEqual:@"watchStarted"] ? Tr(@"history.watchStarted") : action) : nil;
            row.timeText = eventTime(event[@"timestamp"],YES);
            row.contentTintColor = [event[@"action"] localizedCaseInsensitiveContainsString:@"failed"] ? ComponentColor(@"primary") : [event[@"action"] isEqual:@"compressed"] ? ink : ComponentColor(@"muted");
            row.accessibilityExpanded = expanded;
            row.accessibilityLabel = row.toolTip = [NSString stringWithFormat:@"%@  %@  %@",name ?: @"",action,stamp(event[@"timestamp"])];
            place(form,row,24,y,width-48,44);
            y += 44;
            if (!expanded) continue;
            TAForm *panel = [[TAForm alloc] initWithFrame:NSMakeRect(24,y,width-48,0)];
            panel.identifier = [@"historyDetail." stringByAppendingString:event[@"id"]];
            [form addSubview:panel];
            panel.wantsLayer = YES;
            panel.layer.backgroundColor = surface.CGColor;
            CGFloat dy = 8;
            if (name.length && (![action isEqual:row.activity] || [action sizeWithAttributes:@{NSFontAttributeName:TAFont(13,NSFontWeightRegular)}].width > cols[2]-cols[1]-20))
                dy = historyField(panel,@"history.status",action,dy);
            if (!source.length) dy = historyField(panel,@"history.time",stamp(event[@"timestamp"]),dy);
            if (source.length) dy = historyField(panel,@"history.source",source,dy);
            NSString *output = [event[@"outputPath"] isKindOfClass:NSString.class] ? event[@"outputPath"] : nil;
            if (output.length) dy = historyField(panel,@"history.output",output,dy);
            if ([event[@"originalBytes"] isKindOfClass:NSNumber.class] && [event[@"outputBytes"] isKindOfClass:NSNumber.class])
                dy = historyField(panel,@"history.size",[NSString stringWithFormat:@"%@ → %@",TASize([event[@"originalBytes"] longLongValue]),TASize([event[@"outputBytes"] longLongValue])],dy);
            NSString *error = [event[@"error"] isKindOfClass:NSString.class] ? event[@"error"] : nil;
            if (error.length) dy = detail(panel,Tr(error),dy,YES);
            [panel setFrameSize:NSMakeSize(width-48,dy+6)];
            y += dy+6;
        }
    }
    form.frame = NSMakeRect(0,0,width,MAX(size.height,y+20));
    // Preserve the native field editor, including any uncommitted text or IME selection.
    if (editing && previous) {
        NSView *live = previous.documentView;
        NSArray<NSView *> *views = live.subviews;
        NSArray<NSView *> *layout = form.subviews;
        if (views.count >= layout.count) {
            live.frame = form.frame;
            for (NSUInteger i=0;i<layout.count;i++) views[i].frame = layout[i].frame;
        }
        return;
    }
    scroll.documentView = form;
    window.contentView = root;
    [form scrollPoint:NSMakePoint(0,MIN(offset,form.bounds.size.height-size.height))];
}

- (void)controlTextDidChange:(NSNotification *)note {
    NSTextField *field = note.object;
    if ([field isKindOfClass:NSSecureTextField.class]) self.secrets[field.identifier] = field.stringValue;
}

- (void)controlTextDidEndEditing:(NSNotification *)note {
    NSTextField *field = note.object;
    if ([field isKindOfClass:NSSecureTextField.class]) return;
    [self setting:field];
}

- (void)setting:(NSControl *)sender {
    NSString *key = sender.identifier;
    if (!key) return;
    if ([key hasPrefix:@"history."]) {
        NSString *eventID = [key substringFromIndex:@"history.".length];
        NSData *current = [self.expandedHistoryID dataUsingEncoding:NSUTF8StringEncoding] ?: NSData.data;
        NSData *clicked = [eventID dataUsingEncoding:NSUTF8StringEncoding];
        self.expandedHistoryID = ta_disclose(current.bytes,current.length,clicked.bytes,clicked.length) ? eventID : nil;
        [self settingsView];
        NSScrollView *scroll = self.preferences.contentView.subviews.lastObject;
        NSArray<NSView *> *items = [scroll.documentView subviews];
        for (NSView *view in items) {
            if (![view.identifier isEqual:key]) continue;
            [self.preferences makeFirstResponder:view];
            NSRect target = view.frame;
            NSUInteger next = [items indexOfObjectIdenticalTo:view]+1;
            if (self.expandedHistoryID && next < items.count) target = NSUnionRect(target,items[next].frame);
            [view.superview scrollRectToVisible:target];
            break;
        }
        return;
    }
    if ([key hasPrefix:@"pane."]) {
        [self visitPane:[key substringFromIndex:5]];
        [self settingsView];
        return;
    }
    if ([key hasPrefix:@"quality."] && [sender isKindOfClass:NSButton.class]) {
        self.settings[@"quality"]=@(sender.tag);
        self.settings[@"speedPriority"]=@([key isEqual:@"quality.speed"]);
        self.selectedPreset=nil;
    } else if ([key isEqual:@"presets"]) {
        self.selectedPreset = [(NSPopUpButton *)sender selectedItem].representedObject;
        if (self.selectedPreset) [self.settings addEntriesFromDictionary:self.presets[self.selectedPreset]];
    } else if ([key isEqual:@"savePreset"]) {
        [self.preferences makeFirstResponder:nil];
        NSAlert *alert = [NSAlert new];
        alert.messageText = Tr(@"preset.title");
        NSTextField *name = [[NSTextField alloc] initWithFrame:NSMakeRect(0,0,260,26)];
        name.font=TAFont(TABodySize,NSFontWeightRegular);
        name.identifier=@"presetName";
        name.stringValue = self.selectedPreset ?: @"";
        alert.accessoryView = name;
        alert.window.initialFirstResponder = name;
        [alert addButtonWithTitle:Tr(@"preset.save")];
        [alert addButtonWithTitle:Tr(@"common.cancel")];
        if (alert.runModal != NSAlertFirstButtonReturn) return;
        NSString *title = [name.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!title.length || title.length > 80 || [title isEqual:Tr(@"preset.custom")]) { NSBeep(); return; }
        if (self.presets[title] && !confirm(@"preset.replace",@"preset.save")) return;
        NSDictionary *p = Preset(self.settings);
        if (!p) { NSBeep(); return; }
        self.presets[title] = p;
        self.selectedPreset = title;
        [self persist:self.presets file:@"presets.json"];
    } else if ([key isEqual:@"deletePreset"]) {
        if (!self.selectedPreset || !confirm(@"preset.delete",@"preset.delete")) return;
        [self.presets removeObjectForKey:self.selectedPreset];
        self.selectedPreset = nil;
        [self persist:self.presets file:@"presets.json"];
    } else if ([key isEqual:@"watchPath"] || [key isEqual:@"outputDirectory"]) {
        [self choose:key];
        return;
    } else if ([key isEqual:@"resetFolder"]) {
        self.settings[@"outputDirectory"] = NSNull.null;
    } else if ([key isEqual:@"watchEnabled"]) {
        BOOL on = [(TABloodSwitch *)sender state] == NSControlStateValueOn;
        if (on && ![self.settings[@"watchPath"] isKindOfClass:NSString.class]) {
            [(TABloodSwitch *)sender setState:NSControlStateValueOff];
            [self choose:@"watchPath"];
        } else [self watch:on];
        return;
    } else if ([key isEqual:@"clearHistory"]) {
        if (!confirm(@"history.clearConfirm",@"history.clearAction")) return;
        self.expandedHistoryID = nil;
        [self dispatch:@"clearHistory" values:@{}];
    } else if ([key isEqual:@"saveS3Credentials"]) {
        id result = [self.services command:key args:self.secrets];
        if ([result isEqual:@YES]) [self.secrets removeAllObjects];
        else {
            NSAlert *alert = [NSAlert new];
            alert.messageText = Tr(result);
            [alert runModal];
            return;
        }
        [self.preferences makeFirstResponder:nil];
    } else if ([sender isKindOfClass:NSButton.class] && ![sender isKindOfClass:NSPopUpButton.class] && ![sender isKindOfClass:TABloodSwitch.class]) {
        [self.services command:key args:@{@"title":Tr(@"notifications.testTitle"),@"body":Tr(@"notifications.testBody")}];
        return;
    } else if ([sender isKindOfClass:NSSecureTextField.class]) {
        self.secrets[key] = sender.stringValue;
        return;
    } else {
        id value;
        if ([sender isKindOfClass:TABloodSwitch.class]) {
            BOOL on = [(TABloodSwitch *)sender state] == NSControlStateValueOn;
            if (on && [key isEqual:@"overwrite"] && !confirm(@"settings.overwriteConfirm",@"settings.overwriteAction")) {
                [(TABloodSwitch *)sender setState:NSControlStateValueOff];
                return;
            }
            if (on && [key isEqual:@"overwrite"]) self.settings[@"outputDirectory"] = NSNull.null;
            value = @(on);
        } else if ([sender isKindOfClass:NSPopUpButton.class]) {
            value = [(NSPopUpButton *)sender selectedItem].representedObject;
        } else if ([key hasPrefix:@"s3"]) {
            value = [sender.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        } else {
            value = @(sender.integerValue);
            NSMutableDictionary *copy = [self.settings mutableCopy];
            copy[key] = value;
            if (!Preset(copy)) { sender.stringValue = [self.settings[key] description]; NSBeep(); return; }
        }
        if (!value || [self.settings[key] isEqual:value]) return;
        if ([key isEqual:@"quality"]) self.settings[@"speedPriority"]=@NO;
        self.settings[key] = value;
        if (Preset(self.settings)[key]) self.selectedPreset = nil;
        if ([sender isKindOfClass:NSTextField.class]) {
            if ([key hasPrefix:@"s3"]) self.settings[@"s3Enabled"]=@NO;
            [self persist:self.settings file:@"settings.json"];
            [self render];
            dispatch_async(dispatch_get_main_queue(), ^{ [self settingsView]; });
            return;
        }
    }
    [self changed];
}
@end

#import "app.h"

@interface TAForm : NSView
@end
@implementation TAForm
- (BOOL)isFlipped { return YES; }
- (void)cancelOperation:(id)sender { [self.window performClose:sender]; }
@end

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
    label.font = [NSFont systemFontOfSize:16 weight:NSFontWeightBold];
    label.textColor = color;
    place(form,label,38,y+18,form.bounds.size.width-80,22);
}

// Keep the AppKit menu, keyboard navigation and accessibility on the real control.
@interface TAFormatPopup : NSPopUpButton
@end
@implementation TAFormatPopup
- (void)drawRect:(NSRect)dirty {
    NSRect rect = NSInsetRect(self.bounds,.5,.5);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:8 yRadius:8];
    [Token(@"middle") setFill]; [path fill];
    [(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? NSColor.whiteColor : [NSColor.whiteColor colorWithAlphaComponent:.25]) setStroke];
    [path stroke];
    NSColor *ink = self.enabled ? Hex(0xf2f0eb) : NSColor.disabledControlTextColor;
    NSDictionary *attrs = @{NSFontAttributeName:[NSFont systemFontOfSize:TABodySize weight:NSFontWeightMedium], NSForegroundColorAttributeName:ink};
    [self.titleOfSelectedItem drawInRect:NSMakeRect(12,7,NSWidth(rect)-42,20) withAttributes:attrs];
    CGFloat x = NSMaxX(rect)-15;
    NSBezierPath *chevron = [NSBezierPath bezierPath];
    [chevron moveToPoint:NSMakePoint(x-4,14)];
    [chevron lineToPoint:NSMakePoint(x,18)];
    [chevron lineToPoint:NSMakePoint(x+4,14)];
    [ink setStroke]; [chevron stroke];
}
@end

static BOOL confirm(NSString *prompt, NSString *action) {
    NSAlert *alert = [NSAlert new];
    alert.messageText = Tr(prompt);
    [alert addButtonWithTitle:Tr(@"common.cancel")];
    [alert addButtonWithTitle:Tr(action)];
    return alert.runModal == NSAlertSecondButtonReturn;
}

static NSString *stamp(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSISO8601DateFormatter *formatter = [NSISO8601DateFormatter new];
    formatter.formatOptions |= NSISO8601DateFormatWithFractionalSeconds;
    NSDate *date = [formatter dateFromString:value] ?: [[NSISO8601DateFormatter new] dateFromString:value];
    return date ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle] : value;
}

static CGFloat detail(NSView *host, NSString *text, CGFloat y, BOOL secondary) {
    NSTextField *field = [NSTextField wrappingLabelWithString:text];
    field.selectable = YES;
    field.font = [NSFont systemFontOfSize:secondary ? 12 : TABodySize weight:secondary ? NSFontWeightRegular : NSFontWeightSemibold];
    field.textColor = secondary ? NSColor.secondaryLabelColor : NSColor.labelColor;
    CGFloat width = host.bounds.size.width-48;
    field.preferredMaxLayoutWidth = width;
    CGFloat height = ceil([field.cell cellSizeForBounds:NSMakeRect(0,0,width,CGFLOAT_MAX)].height)+4;
    place(host,field,24,y,width,height);
    field.autoresizingMask = NSViewWidthSizable;
    return y+height+4;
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

- (void)settingsView {
    NSWindow *window = self.preferences;
    if (!window) return;
    window.contentMinSize = NSMakeSize(700,500);
    window.title = Tr(@"settings.heading");
    if (!self.pane) self.pane = @"images";
    NSView *old = window.contentView;
    NSScrollView *previous = [old.subviews.lastObject isKindOfClass:NSScrollView.class] ? (id)old.subviews.lastObject : nil;
    CGFloat offset = [old.identifier isEqual:self.pane] ? previous.contentView.bounds.origin.y : 0;
    if ([old.identifier isEqual:self.pane] && [window.firstResponder isKindOfClass:NSTextView.class]) return;
    NSSize size = old.bounds.size;
    TAForm *root = [[TAForm alloc] initWithFrame:NSMakeRect(0,0,size.width,size.height)];
    root.identifier = self.pane;
    root.wantsLayer = YES;
    BOOL dark = [[window.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua,NSAppearanceNameAqua]] isEqual:NSAppearanceNameDarkAqua];
    BOOL images = [self.pane isEqual:@"images"];
    NSColor *surface = dark ? Token(@"base") : NSColor.whiteColor;
    NSColor *accent = dark ? Token(@"primary") : Token(@"accent");
    NSColor *canvas = dark ? Token(@"canvas") : Hex(0xf2f0eb);
    NSColor *ink = dark ? Hex(0xf2f0eb) : Token(@"base");
    root.layer.backgroundColor = canvas.CGColor;
    plate(root,NSMakeRect(0,0,155,size.height),0,dark ? surface : NSColor.whiteColor);
    NSArray *panes = @[@"images",@"automation",@"general",@"cloud",@"history"];
    NSArray *titles = @[@"settings.images",@"settings.automation",@"settings.general",@"s3.heading",@"history.heading"];
    NSArray *symbols = @[@"photo",@"bolt",@"slider.horizontal.3",@"icloud",@"clock.arrow.circlepath"];
    for (NSUInteger i=0; i<panes.count; i++) {
        NSButton *button = settingButton(self,Tr(titles[i]),[@"pane." stringByAppendingString:panes[i]]);
        button.bordered = NO;
        button.alignment = NSTextAlignmentLeft;
        button.image = [NSImage imageWithSystemSymbolName:symbols[i] accessibilityDescription:nil];
        button.imagePosition = NSImageLeading;
        BOOL selected = [self.pane isEqual:panes[i]];
        button.font = [NSFont systemFontOfSize:TABodySize weight:selected ? NSFontWeightSemibold : NSFontWeightMedium];
        button.contentTintColor = selected ? Token(@"base") : ink;
        CGFloat sy = 16+39*i;
        if (selected) plate(root,NSMakeRect(8,sy,139,33),16.5,Token(@"tint"));
        place(root,button,16,sy,131,33);
    }
    NSBox *line = [NSBox new];
    line.boxType = NSBoxSeparator;
    line.autoresizingMask = NSViewHeightSizable;
    place(root,line,155,0,1,size.height);
    NSScrollView *scroll = [NSScrollView new];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = !images;
    if (images) scroll.scrollerStyle = NSScrollerStyleLegacy;
    scroll.drawsBackground = NO;
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    place(root,scroll,156,0,size.width-156,size.height);
    CGFloat width = scroll.contentSize.width;
    TAForm *form = [[TAForm alloc] initWithFrame:NSMakeRect(0,0,width,0)];
    form.autoresizingMask = NSViewWidthSizable;
    CGFloat y = 20, x = MIN(222,width*.39), room = width-x-24;
    NSUInteger selected = [panes indexOfObject:self.pane];
    if (selected == NSNotFound) return;
    NSView *card = nil;
    if (images) {
        y = 24;
        room = 224;
        x = width-40-room;
    } else {
        place(form,Label(Tr(titles[selected]),18,YES),24,y,width-48,26);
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
        if ([kind isEqual:@"segments"]) {
            plate(form,NSMakeRect(24,y,width-48,124),12,surface);
            heading(form,title,y,accent);
            NSView *track = plate(form,NSMakeRect(40,y+56,width-80,52),26,canvas);
            track.layer.borderWidth = 1;
            track.layer.borderColor = [ink colorWithAlphaComponent:.14].CGColor;
            NSArray *choices = [parts[4] componentsSeparatedByString:@","];
            CGFloat cell = (width-96)/choices.count;
            for (NSUInteger i=0; i<choices.count; i++) {
                NSArray *pair=[choices[i] componentsSeparatedByString:@":"];
                NSButton *button=settingButton(self,Tr(pair[1]),@"quality");
                button.tag=[pair[0] integerValue];
                button.bordered=NO;
                button.font=[NSFont systemFontOfSize:TABodySize weight:NSFontWeightMedium];
                button.cell.wraps=YES;
                BOOL active=button.tag==[value integerValue];
                if (active) plate(form,NSMakeRect(45+cell*i,y+61,cell-3,42),21,accent);
                button.contentTintColor=active ? (dark ? Token(@"base") : NSColor.whiteColor) : (dark ? Hex(0xbacdc6) : NSColor.secondaryLabelColor);
                button.accessibilityValue=active?@YES:@NO;
                place(form,button,49+cell*i,y+61,cell-11,42);
            }
            y+=148;
            continue;
        }
        if (images && ([key isEqual:@"overwrite"] || [key isEqual:@"presets"] || [key isEqual:@"resizeEnabled"])) {
            if (card) {
                card.frame = NSMakeRect(24,NSMinY(card.frame),width-48,y-NSMinY(card.frame));
                y += 24;
            }
            card = plate(form,NSMakeRect(24,y,width-48,1),12,surface);
            if ([key isEqual:@"overwrite"]) {
                heading(form,Tr(@"settings.saveHeading"),y,accent);
                y+=56;
            } else y+=16;
        }
        NSControl *control = nil;
        CGFloat w = room;
        if ([kind isEqual:@"button"]) {
            NSButton *b = settingButton(self,title,key);
            [b sizeToFit];
            place(form,b,x,y,MIN(b.frame.size.width+12,room),28);
            y += 36;
            continue;
        }
        NSTextField *label = [NSTextField wrappingLabelWithString:title];
        label.font=[NSFont systemFontOfSize:TABodySize];
        if (images) {
            label.textColor=disabled ? NSColor.disabledControlTextColor : ink;
            place(form,label,38,y+6,x-42,38);
        } else place(form,label,24,y+4,x-30,38);
        if ([kind isEqual:@"presets"]) {
            NSPopUpButton *popup = [NSPopUpButton new];
            [popup addItemWithTitle:Tr(@"preset.custom")];
            for (NSString *name in [self.presets.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
                [popup addItemWithTitle:name];
                popup.lastItem.representedObject = name;
                if ([name isEqual:self.selectedPreset]) [popup selectItem:popup.lastItem];
            }
            control = popup;
            y += 34;
            NSButton *save = settingButton(self,Tr(@"preset.save"),@"savePreset");
            NSButton *remove = settingButton(self,Tr(@"preset.delete"),@"deletePreset");
            remove.enabled = self.selectedPreset != nil;
            CGFloat half = MAX(room/2-4,MAX(save.intrinsicContentSize.width,remove.intrinsicContentSize.width));
            place(form,save,x+room-2*half-8,y,half,28);
            place(form,remove,x+room-half,y,half,28);
            y -= 34;
        } else if ([kind isEqual:@"choice"]) {
            NSPopUpButton *popup = [NSPopUpButton new];
            if (dark && images) popup = [TAFormatPopup new];
            for (NSString *pair in [parts[4] componentsSeparatedByString:@","]) {
                NSArray *option = [pair componentsSeparatedByString:@":"];
                [popup addItemWithTitle:Tr(option[1])];
                popup.lastItem.representedObject = option[0];
                if ([option[0] isEqual:value]) [popup selectItem:popup.lastItem];
            }
            control = popup;
        } else if ([kind isEqual:@"toggle"]) {
            NSSwitch *toggle = [NSSwitch new];
            toggle.state = [value boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
            control = toggle;
            w = 42;
        } else if ([kind isEqual:@"slider"]) {
            NSSlider *slider = [NSSlider sliderWithValue:[value doubleValue] minValue:20 maxValue:100 target:nil action:nil];
            slider.continuous = NO;
            w -= 58;
            place(form,Label([NSString stringWithFormat:@"%@%%",value],TABodySize,NO),x+w+8,y+4,50,22);
            control = slider;
        } else if ([kind isEqual:@"folder"]) {
            NSButton *choose = settingButton(self,Tr(@"common.choose"),key);
            place(form,choose,x,y,130,28);
            if (value && [key isEqual:@"outputDirectory"]) place(form,settingButton(self,Tr(@"settings.reset"),@"resetFolder"),x+136,y,room-136,28);
            y += 32;
            NSTextField *path = Label(value ?: Tr([key isEqual:@"watchPath"] ? @"watch.unselected" : @"settings.sameFolder"),12,NO);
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
            control = field;
        }
        if ([key isEqual:@"s3Enabled"] && ![value boolValue]) {
            disabled = ![s[@"s3Bucket"] length] || ![s[@"s3Region"] length] ||
                ![[self.services command:@"hasS3Credentials" args:@{}] boolValue];
        }
        if ([control isKindOfClass:NSTextField.class] || [control isKindOfClass:NSPopUpButton.class])
            control.font = [NSFont systemFontOfSize:TABodySize];
        control.identifier = key;
        control.target = self;
        control.action = @selector(setting:);
        control.enabled = !disabled;
        control.accessibilityLabel = title;
        CGFloat cx = images ? width-40-w : x;
        if (images && [kind isEqual:@"toggle"]) {
            [(NSSwitch *)control setControlSize:NSControlSizeSmall];
            cx+=5;
        }
        place(form,control,cx,y,w,images?32:28);
        y += [kind isEqual:@"presets"] ? 74 : images ? 48 : 40;
        if ([key isEqual:@"overwrite"] && [value boolValue]) y = detail(form,Tr(@"settings.overwriteWarning"),y,YES);
    }
    if (card) card.frame = NSMakeRect(24,NSMinY(card.frame),width-48,y-NSMinY(card.frame));
    if ([self.pane isEqual:@"automation"]) y = diagnostics(form,[self.services command:@"getNotificationDiagnostics" args:@{}],y);
    if ([self.pane isEqual:@"history"]) {
        if (![self.queue[@"history"] count]) y = detail(form,Tr(@"history.empty"),y,YES);
        for (NSDictionary *event in self.queue[@"history"]) {
            y = detail(form,[NSString stringWithFormat:@"%@   %@",Tr([@"history.action." stringByAppendingString:event[@"action"]]),stamp(event[@"timestamp"])],y+8,NO);
            for (NSString *key in @[@"file",@"outputPath",@"error"]) {
                id text = event[key];
                if ([text isKindOfClass:NSString.class] && [text length]) y = detail(form,[key isEqual:@"error"] ? Tr(text) : text,y,YES);
            }
            if ([event[@"originalBytes"] isKindOfClass:NSNumber.class] && [event[@"outputBytes"] isKindOfClass:NSNumber.class])
                y = detail(form,[NSString stringWithFormat:@"%@ → %@",TASize([event[@"originalBytes"] longLongValue]),TASize([event[@"outputBytes"] longLongValue])],y,YES);
        }
    }
    form.frame = NSMakeRect(0,0,width,MAX(size.height,y+20));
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
    if ([key hasPrefix:@"pane."]) {
        [self.preferences makeFirstResponder:nil];
        [self.secrets removeAllObjects];
        self.pane = [key substringFromIndex:5];
        [self settingsView];
        return;
    }
    if ([key isEqual:@"quality"] && [sender isKindOfClass:NSButton.class]) {
        self.settings[key]=@(sender.tag);
        self.selectedPreset=nil;
    } else if ([key isEqual:@"presets"]) {
        self.selectedPreset = [(NSPopUpButton *)sender selectedItem].representedObject;
        if (self.selectedPreset) [self.settings addEntriesFromDictionary:self.presets[self.selectedPreset]];
    } else if ([key isEqual:@"savePreset"]) {
        [self.preferences makeFirstResponder:nil];
        NSAlert *alert = [NSAlert new];
        alert.messageText = Tr(@"preset.title");
        NSTextField *name = [[NSTextField alloc] initWithFrame:NSMakeRect(0,0,260,26)];
        name.font=[NSFont systemFontOfSize:TABodySize];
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
        BOOL on = [(NSSwitch *)sender state] == NSControlStateValueOn;
        if (on && ![self.settings[@"watchPath"] isKindOfClass:NSString.class]) {
            [(NSSwitch *)sender setState:NSControlStateValueOff];
            [self choose:@"watchPath"];
        } else [self watch:on];
        return;
    } else if ([key isEqual:@"clearHistory"]) {
        if (!confirm(@"history.clearConfirm",@"history.clearAction")) return;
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
    } else if ([sender isKindOfClass:NSButton.class] && ![sender isKindOfClass:NSPopUpButton.class]) {
        [self.services command:key args:@{@"title":Tr(@"notifications.testTitle"),@"body":Tr(@"notifications.testBody")}];
        return;
    } else if ([sender isKindOfClass:NSSecureTextField.class]) {
        self.secrets[key] = sender.stringValue;
        return;
    } else {
        id value;
        if ([sender isKindOfClass:NSSwitch.class]) {
            BOOL on = [(NSSwitch *)sender state] == NSControlStateValueOn;
            if (on && [key isEqual:@"overwrite"] && !confirm(@"settings.overwriteConfirm",@"settings.overwriteAction")) {
                [(NSSwitch *)sender setState:NSControlStateValueOff];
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

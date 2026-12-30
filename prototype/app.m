#import "app.h"
#import <mach/mach.h>
extern int vips_init(const char *);
extern void vips_cache_set_max(int);
static NSDictionary *config;
static Tiny *app;
static id JSON(NSData *data) {
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}
static NSData *Bytes(id value) { return [NSJSONSerialization dataWithJSONObject:value options:0 error:nil]; }
static id Read(NSString *path) { return JSON([NSData dataWithContentsOfFile:path]); }
NSDictionary *TALocale(void) { return config[@"translations"][app.settings[@"language"]]; }
NSString *Tr(NSString *key) { return config[@"translations"][app.settings[@"language"]?:@"vi"][key] ?: key; }
NSString *TASize(long long bytes) { return [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]; }
NSDictionary *Preset(NSDictionary *settings) {
    NSData *d = Bytes(settings);
    uint8_t out[2048];
    size_t n = ta_preset(d.bytes,d.length,out,sizeof out);
    return n && n <= sizeof out ? JSON([NSData dataWithBytes:out length:n]) : nil;
}
static id Value(id value) { return value == NSNull.null ? nil : value; }

// Leave room for the rest of the system. A failed sample disables parallelism.
static uint64_t parallelBudget(NSDictionary *options) {
    NSProcessInfo *system=NSProcessInfo.processInfo;
    if (![options[@"autoParallel"] boolValue] || [options[@"overwrite"] boolValue] ||
        [options[@"s3Enabled"] boolValue] || system.activeProcessorCount<4 ||
        system.thermalState>=NSProcessInfoThermalStateSerious) return 0;
    vm_statistics64_data_t vm;
    mach_msg_type_number_t count=HOST_VM_INFO64_COUNT;
    mach_port_t host=mach_host_self();
    kern_return_t statusCode=host_statistics64(host,HOST_VM_INFO64,(host_info64_t)&vm,&count);
    mach_port_deallocate(mach_task_self(),host);
    if (statusCode!=KERN_SUCCESS) return 0;
    uint64_t available=((uint64_t)vm.free_count+vm.inactive_count)*vm_page_size;
    return MIN(system.physicalMemory/8,available/2);
}

@interface Tiny ()
@property BOOL probing, historyRefreshPending;
@property NSUInteger peakJobs, pendingImports;
@end

@implementation Tiny
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _directory = NSProcessInfo.processInfo.environment[@"TINY_ASSETS_DATA"] ?:
        [[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support"] stringByAppendingPathComponent:config[@"directory"]];
    _settings = [config[@"defaults"] mutableCopy];
    NSDictionary *stored = Read([_directory stringByAppendingPathComponent:@"settings.json"]);
    if ([stored isKindOfClass:NSDictionary.class]) {
        for (NSString *k in _settings.allKeys) {
            id v = stored[k], base = _settings[k];
            if (!v) continue;
            if (base == NSNull.null) {
                if ([v isKindOfClass:NSString.class] && [v isAbsolutePath]) _settings[k]=v;
            } else if ([base isKindOfClass:NSString.class] && [v isKindOfClass:NSString.class]) _settings[k]=v;
            else if ([base isKindOfClass:NSNumber.class] && [v isKindOfClass:NSNumber.class] &&
                     (CFGetTypeID((__bridge CFTypeRef)base)==CFGetTypeID((__bridge CFTypeRef)v))) _settings[k]=v;
        }
    }
    // Migrate legacy Classic profiles without changing compression or privacy settings.
    _settings[@"theme"]=@"blood";
    _settings[@"backgroundStyle"]=@"solid";
    if ([_settings[@"glassOpacity"] integerValue]<20 || [_settings[@"glassOpacity"] integerValue]>100) _settings[@"glassOpacity"]=@70;
    if (![@[@"topCenter",@"topRight",@"topLeft",@"bottomRight",@"bottomLeft"] containsObject:_settings[@"dropCorner"]]) _settings[@"dropCorner"]=@"topRight";
    if (!Preset(_settings)) [_settings addEntriesFromDictionary:Preset(config[@"defaults"])];
    if (!config[@"translations"][_settings[@"language"]]) _settings[@"language"]=@"vi";
    if ([_settings[@"overwrite"] boolValue]) _settings[@"outputDirectory"]=NSNull.null;
    id history = Read([_directory stringByAppendingPathComponent:@"history.json"]);
    _queue = @{@"jobs":@[],@"history":[history isKindOfClass:NSArray.class]?history:@[],@"paused":@NO};
    NSData *initial=Bytes(_queue);
    uint8_t summary[512];
    if (!ta_summary(initial.bytes,initial.length,summary,sizeof summary)) {
        _queue=@{@"jobs":@[],@"history":@[],@"paused":@NO};
        _notice=Tr(@"error.historyInvalid");
    }
    id saved = Read([_directory stringByAppendingPathComponent:@"presets.json"]);
    _presets = [NSMutableDictionary dictionary];
    if ([saved isKindOfClass:NSDictionary.class]) for (NSString *name in saved)
        if ([saved[name] isKindOfClass:NSDictionary.class] && Preset(saved[name])) _presets[name]=Preset(saved[name]);
    for (NSString *name in [_presets.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)])
        if ([_presets[name] isEqual:Preset(_settings)]) { _selectedPreset=name; break; }
    _pane=@"images";
    _secrets=[NSMutableDictionary dictionary];
    return self;
}
- (void)persist:(id)value file:(NSString *)name {
    [NSFileManager.defaultManager createDirectoryAtPath:_directory withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
    NSString *path = [_directory stringByAppendingPathComponent:name];
    if (![Bytes(value) writeToFile:path atomically:YES]) _notice=Tr(@"error.operationFailed");
    else [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:path error:nil];
}
- (void)dispatch:(NSString *)action values:(NSDictionary *)values {
    NSMutableDictionary *event=[values mutableCopy];
    event[@"action"]=action;
    if ([action isEqual:@"enqueue"] || [action isEqual:@"history"]) event[@"id"]=event[@"id"] ?: NSUUID.UUID.UUIDString;
    event[@"timestamp"]=[NSISO8601DateFormatter stringFromDate:NSDate.date timeZone:[NSTimeZone timeZoneForSecondsFromGMT:0] formatOptions:NSISO8601DateFormatWithInternetDateTime|NSISO8601DateFormatWithFractionalSeconds];
    NSData *a=Bytes(_queue), *b=Bytes(event);
    NSMutableData *out=[NSMutableData dataWithLength:a.length+4096];
    size_t n=ta_queue(a.bytes,a.length,b.bytes,b.length,out.mutableBytes,out.length);
    if (n>out.length) {
        out.length=n;
        n=ta_queue(a.bytes,a.length,b.bytes,b.length,out.mutableBytes,out.length);
    }
    if (!n || n>out.length) { _notice=Tr(@"error.historyInvalid"); return; }
    out.length=n;
    NSDictionary *next=JSON(out);
    if (![next[@"history"] isEqual:_queue[@"history"]]) {
        [self persist:next[@"history"] file:@"history.json"];
        // Combine events from the same import instead of rebuilding the modal per file.
        if (_preferences && [_pane isEqual:@"history"] && !_historyRefreshPending) {
            _historyRefreshPending = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                self.historyRefreshPending = NO;
                if (self.preferences && [self.pane isEqual:@"history"]) [self settingsView];
            });
        }
    }
    _queue=next;
}
- (void)enqueue:(NSArray *)paths watch:(BOOL)watch {
    _pendingImports++;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSArray *files=TAFiles(paths);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.pendingImports--;
            self.notice=files.count ? nil : Tr(@"error.noImages");
            for (NSString *file in files) {
                NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:file error:nil];
                [self dispatch:@"enqueue" values:@{@"source":file,@"name":file.lastPathComponent,@"originalBytes":attrs[NSFileSize]?:@0,@"historyAction":watch?@"watchDetected":@"detected"}];
            }
            [self pump];
        });
    });
}
- (void)finish:(NSString *)identifier result:(NSDictionary *)result {
    if (result[@"error"]) {
        _failed++;
        [self dispatch:@"fail" values:@{@"id":identifier,@"error":result[@"error"]}];
    } else {
        _completed++;
        _savings+=MAX(0,[result[@"savedBytes"] longLongValue]);
        if (![result[@"skipped"] boolValue]) _saved++;
        [self dispatch:@"complete" values:@{@"id":identifier,@"result":result}];
    }
    // A sibling may still be processing. Only inspect the job that just finished.
    for (NSDictionary *job in _queue[@"jobs"]) {
        if ([job[@"id"] isEqual:identifier] && [job[@"state"] isEqual:@"processing"]) {
            if (_testing) exit(2);
            [self dispatch:@"fail" values:@{@"id":identifier, @"error":@"error.operationFailed"}];
            break;
        }
    }
    [self pump];
}
- (void)launch:(NSDictionary *)job options:(NSDictionary *)options {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSDictionary *result=Value(job[@"result"]) ?: TACompress(job[@"source"],options);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (result[@"outputPath"]) [self.services command:@"ignore" args:@{@"path":result[@"outputPath"],@"outputFingerprint":result[@"outputFingerprint"]}];
            if (!result[@"error"] && [options[@"s3Enabled"] boolValue]) {
                [self dispatch:@"upload" values:@{@"id":job[@"id"],@"result":result}];
                [self render];
                [self.services command:@"upload" args:@{@"id":job[@"id"],@"result":result,@"settings":options}];
            } else [self finish:job[@"id"] result:result];
        });
    });
}
- (NSDictionary *)nextQueued {
    for (NSDictionary *job in _queue[@"jobs"]) if ([job[@"state"] isEqual:@"queued"]) return job;
    return nil;
}
- (void)claim:(NSDictionary *)job options:(NSDictionary *)options estimate:(uint64_t)bytes {
    _probing=NO;
    NSString *identifier=job[@"id"];
    // Files may have been removed, retried, or paused while probing the header.
    if ([_queue[@"paused"] boolValue] || ![options isEqual:_settings] ||
        ![[self nextQueued][@"id"] isEqual:identifier]) { [self pump]; return; }
    [self dispatch:@"start" values:@{@"id":identifier,@"reservedBytes":@(bytes==UINT64_MAX?0:bytes),
        @"budget":@(parallelBudget(options))}];
    for (NSDictionary *claimed in _queue[@"jobs"]) {
        if ([claimed[@"id"] isEqual:identifier] && [claimed[@"state"] isEqual:@"processing"]) {
            [self launch:claimed options:options];
            [self pump];
            return;
        }
    }
    // The second job did not fit. Completion of the first will wake the queue.
    [self render];
}
- (void)pump {
    NSUInteger active=0;
    BOOL exclusive=NO;
    for (NSDictionary *job in _queue[@"jobs"]) if ([job[@"state"] isEqual:@"processing"]) {
        active++;
        if (![job[@"reservedBytes"] unsignedLongLongValue]) exclusive=YES;
    }
    _peakJobs=MAX(_peakJobs,active);
    _running=active>0 || _probing || (![_queue[@"paused"] boolValue] && [self nextQueued]!=nil);
    [self render];
    if (_probing || [_queue[@"paused"] boolValue] || active>=2 || exclusive) return;
    NSDictionary *next=[self nextQueued];
    if (next) {
        NSDictionary *options=[_settings copy];
        if (!parallelBudget(options) || Value(next[@"result"])) {
            if (!active) [self claim:next options:options estimate:0];
            return;
        }
        // At most one pending probe keeps admission FIFO without blocking AppKit.
        _probing=YES;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
            uint64_t bytes=TAJobMemory(next[@"source"],options);
            dispatch_async(dispatch_get_main_queue(), ^{
                [self claim:next options:options estimate:bytes];
            });
        });
        return;
    }
    if (active || _pendingImports) return;
    if (_testing) {
        printf("%ld saved · %ld skipped · %ld failed · peak=%lu\n",(long)_saved,(long)(_completed-_saved),(long)_failed,(unsigned long)_peakJobs);
        exit(_failed||!_completed);
    }
    if (_completed+_failed && ![_queue[@"paused"] boolValue]) {
        NSString *body=[[[Tr(@"notifications.body") stringByReplacingOccurrencesOfString:@"{completed}" withString:@(_completed).stringValue] stringByReplacingOccurrencesOfString:@"{failed}" withString:@(_failed).stringValue] stringByReplacingOccurrencesOfString:@"{saved}" withString:TASize(MAX(0,_savings))];
        _completed=_failed=_saved=_savings=0;
        if ([_settings[@"notificationsEnabled"] boolValue]) [_services command:@"notify" args:@{@"title":Tr(@"notifications.title"),@"body":body}];
    }
}
- (void)watch:(BOOL)on {
    BOOL ok=on && Value(_settings[@"watchPath"]) && [[_services command:@"startWatch" args:_settings] boolValue];
    if (!ok) [_services command:@"stopWatch" args:@{}];
    _settings[@"watchEnabled"]=@(ok);
    if (on && !ok) _notice=Tr(@"error.watchDirectory");
    [self dispatch:@"history" values:@{@"historyAction":ok?@"watchStarted":on?@"watchFailed":@"watchStopped",@"source":Value(_settings[@"watchPath"])?:@""}];
    [self changed];
}
- (void)changed {
    [self persist:_settings file:@"settings.json"];
    [self menu]; [self render]; [self settingsView];
}
// Only explicit user actions (Dock, tray, notifications) request app activation.
- (void)show {
    if (!NSApp.active) [NSApp activate];
    if (!_window.keyWindow) [_window makeKeyAndOrderFront:nil];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag { [self show]; return NO; }
- (void)applicationWillTerminate:(NSNotification *)note { TAStopCorner(); [_services command:@"stopWatch" args:@{}]; }
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    NSApp.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSDictionary *env=NSProcessInfo.processInfo.environment;
    _testing=env[@"TINY_ASSETS_QA_DROP"]!=nil && env[@"TINY_ASSETS_DATA"]!=nil;
    if (_testing) {
        _settings[@"s3Enabled"]=@NO;
        _settings[@"overwrite"]=@NO;
        _settings[@"watchEnabled"]=@NO;
    }
    _services=[[TAServices alloc] initWithDirectory:_directory];
    _services.busy=^BOOL(NSString *file) {
        for (NSDictionary *job in app.queue[@"jobs"]) if ([job[@"source"] isEqual:file] && [@[@"queued",@"processing"] containsObject:job[@"state"]]) return YES;
        return NO;
    };
    _services.event=^(NSString *key,id payload){
        if ([key isEqual:@"upload"]) {
            for (NSDictionary *job in app.queue[@"jobs"]) if ([job[@"id"] isEqual:payload[@"id"]]) {
                NSMutableDictionary *result=[job[@"result"] mutableCopy];
                [result addEntriesFromDictionary:payload];
                [app finish:job[@"id"] result:result]; break;
            }
        } else if ([key isEqual:@"watch"]) [app enqueue:@[payload] watch:YES];
        else if ([key isEqual:@"watchFailed"]) { app.notice=Tr(payload); [app watch:NO]; }
        else if ([key isEqual:@"history"]) [app dispatch:@"history" values:@{@"historyAction":payload}];
        else if ([key isEqual:@"openMain"]) [app show];
        else if ([key isEqual:@"notificationDiagnostics"]) { app.diagnostics=payload; if ([app.pane isEqual:@"automation"]) [app settingsView]; }
    };
    [self menu]; [self render];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){ [app render]; }];
    [NSDistributedNotificationCenter.defaultCenter addObserverForName:@"AppleInterfaceThemeChangedNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){ [app render]; [app settingsView]; }];
#ifdef TA_UI_TEST
    if (env[@"TA_BENCH_DIR"]) {
        extern void BenchGUI(Tiny *);
        [self show];
        BenchGUI(self);
        return;
    }
    extern void TestUI(Tiny *);
    @try { TestUI(self); }
    @catch (NSException *error) { fprintf(stderr, "UI QA failed: %s\n", error.reason.UTF8String); exit(1); }
    exit(0);
#endif
    if (_testing) {
        NSPasteboard *board=[NSPasteboard pasteboardWithUniqueName];
        [board writeObjects:@[[NSURL fileURLWithPath:env[@"TINY_ASSETS_QA_DROP"]]]];
        [(DropView *)_window.contentView acceptDrop:board];
        [board releaseGlobally];
    } else {
        [_window makeKeyAndOrderFront:nil];
        if ([_settings[@"watchEnabled"] boolValue]) [self watch:YES];
    }
}
@end

static int cli(NSArray *args) {
    NSData *inData=Bytes(args);
    NSMutableData *out=[NSMutableData dataWithLength:inData.length*3+4096];
    size_t n=ta_cli(inData.bytes,inData.length,out.mutableBytes,out.length);
    if (!n || n>out.length) return 2;
    out.length=n;
    NSDictionary *parsed=JSON(out);
    NSMutableDictionary *options=[app.settings mutableCopy];
    [options addEntriesFromDictionary:parsed[@"options"]];
    if (parsed[@"options"][@"quality"]) options[@"speedPriority"]=@NO;
    options[@"s3Enabled"]=parsed[@"s3"];
    app.settings=options;
    if ([parsed[@"error"] length]) {
        fprintf(stderr,"%s\n",[Tr(parsed[@"error"]) stringByReplacingOccurrencesOfString:@"{value}" withString:parsed[@"argument"]].UTF8String);
        return 2;
    }
    if ([parsed[@"help"] boolValue]) {
        puts([Tr(@"cli.usage") stringByReplacingOccurrencesOfString:@"pnpm compress" withString:@"tiny-assets"].UTF8String);
        return 0;
    }
    if (!Preset(options) || ([options[@"resizeEnabled"] boolValue] && [options[@"resizeMode"] isEqual:@"dimensions"] &&
        ![options[@"resizeMethod"] isEqual:@"scale"] && [options[@"width"] longLongValue]*[options[@"height"] longLongValue]>256000000)) {
        fprintf(stderr,"%s\n",Tr(@"error.pixelLimit").UTF8String);
        return 2;
    }
    NSArray *files=TAFiles(parsed[@"paths"]);
    if (!files.count) { fprintf(stderr,"%s\n",Tr(@"error.noImages").UTF8String); return 1; }
    int code=0;
    for (NSUInteger i=0; i<files.count;) @autoreleasepool {
        uint64_t budget=parallelBudget(options);
        BOOL pair=budget && i+1<files.count &&
            ta_can_pair(TAJobMemory(files[i],options),TAJobMemory(files[i+1],options),budget);
        __block NSDictionary *second=nil;
        dispatch_group_t group=dispatch_group_create();
        if (pair) {
            NSString *other=files[i+1];
            dispatch_group_async(group,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
                second=TACompress(other,options);
            });
        }
        NSDictionary *first=TACompress(files[i],options);
        dispatch_group_wait(group,DISPATCH_TIME_FOREVER);
        // File writes use exclusive links. Keep CLI output in input order.
        for (NSDictionary *result in (pair ? @[first,second] : @[first])) {
            NSString *file=files[i++];
            if (result[@"error"]) {
                fprintf(stderr,"%s: %s\n",file.UTF8String,Tr(result[@"error"]).UTF8String);
                code=1; continue;
            }
            printf("%s\t%s\t%s → %s\t%s\n",Tr([result[@"skipped"] boolValue]?@"queue.noReduction":@"common.done").UTF8String,file.lastPathComponent.UTF8String,
                TASize([result[@"originalBytes"] longLongValue]).UTF8String,TASize([result[@"outputBytes"] longLongValue]).UTF8String,[result[@"outputPath"] UTF8String]);
            if ([parsed[@"s3"] boolValue]) {
                NSDictionary *env=NSProcessInfo.processInfo.environment;
                NSString *remote=TAPutObject(options,result,@{@"accessKeyId":env[@"AWS_ACCESS_KEY_ID"]?:@"",
                    @"secretAccessKey":env[@"AWS_SECRET_ACCESS_KEY"]?:@"",@"sessionToken":env[@"AWS_SESSION_TOKEN"]?:@""});
                if ([remote hasPrefix:@"s3://"]) puts(remote.UTF8String);
                else { fprintf(stderr,"%s\n",Tr(remote).UTF8String); code=1; }
            }
        }
    }
    return code;
}

int main(int argc, char **argv) {
    @autoreleasepool {
#ifdef TA_UI_TEST
        if (!NSProcessInfo.processInfo.environment[@"TINY_ASSETS_DATA"]) return 2;
#endif
        if (vips_init(argv[0])) return 1;
        vips_cache_set_max(0);
        config=Read([NSBundle.mainBundle pathForResource:@"config" ofType:@"json"]);
        if (!config) return 1;
        app=[Tiny new];
        if (argc>1) return cli([NSProcessInfo.processInfo.arguments subarrayWithRange:NSMakeRange(1,argc-1)]);
        [NSApplication sharedApplication];
        NSApp.delegate=app;
        [NSApp setActivationPolicy:NSProcessInfo.processInfo.environment[@"TINY_ASSETS_QA_DROP"]?NSApplicationActivationPolicyAccessory:NSApplicationActivationPolicyRegular];
        [NSApp run];
    }
    return 0;
}

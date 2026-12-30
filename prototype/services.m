#import "services.h"
#import <AppKit/AppKit.h>
#import <Security/Security.h>
#import <UserNotifications/UserNotifications.h>
#import <CommonCrypto/CommonDigest.h>
#import <curl/curl.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>

static NSString *hexString(NSData *data) {
    const uint8_t *bytes = data.bytes;
    NSMutableString *hex = [NSMutableString string];
    for (NSUInteger i = 0; i < data.length; i++) [hex appendFormat:@"%02x", bytes[i]];
    return hex;
}

NSString *TASHA256(NSData *data) {
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    return hexString([NSData dataWithBytes:digest length:sizeof digest]);
}

static NSData *snapshot(NSString *file, NSUInteger limit) {
    int fd = open(file.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return nil;
    struct stat st;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_size <= 0 || st.st_size > limit) {
        close(fd);
        return nil;
    }
    NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    NSData *data = [handle readDataUpToLength:st.st_size error:nil];
    [handle closeAndReturnError:nil];
    return data.length == st.st_size ? data : nil;
}

static NSString *clean(id text) {
    return [text isKindOfClass:NSString.class] ?
        [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

static BOOL matches(NSString *s, NSString *pattern) {
    return [s rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound;
}

static NSDictionary *validatedCredentials(NSDictionary *input) {
    if (![input isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    NSDictionary *limits = @{@"accessKeyId": @128, @"secretAccessKey": @4096, @"sessionToken": @16384};
    for (NSString *key in limits) {
        id value = input[key];
        if ([key isEqual:@"sessionToken"] && (!value || [value isEqual:@""])) continue;
        NSString *s = clean(value);
        if (!s.length || s.length > [limits[key] unsignedIntegerValue] ||
            [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
        out[key] = s;
    }
    return out;
}

// Separate item from Electron safeStorage. Do not read or replace legacy credentials.
static NSDictionary *keychainQuery(void) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: [NSBundle.mainBundle.bundleIdentifier ?: @"dev.kuro.tinypng" stringByAppendingString:@".blood.s3"],
             (__bridge id)kSecAttrAccount: @"AWS"};
}

static id saveCredentials(NSDictionary *input) {
    NSDictionary *valid = validatedCredentials(input);
    if (!valid) return @"error.s3Credentials";
    NSDictionary *value = @{(__bridge id)kSecValueData:[NSJSONSerialization dataWithJSONObject:valid options:0 error:nil]};
    NSMutableDictionary *record = [keychainQuery() mutableCopy];
    [record addEntriesFromDictionary:value];
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)record, NULL);
    if (status == errSecDuplicateItem)
        status = SecItemUpdate((__bridge CFDictionaryRef)keychainQuery(), (__bridge CFDictionaryRef)value);
    return status == errSecSuccess ? @YES : @"error.s3Encryption";
}

static NSDictionary *readCredentials(void) {
    NSMutableDictionary *q = [keychainQuery() mutableCopy];
    q[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef ref = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &ref) != errSecSuccess) return nil;
    NSData *data = CFBridgingRelease(ref);
    return validatedCredentials([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]);
}

static size_t discardResponse(char *bytes, size_t size, size_t count, void *ctx) { return size * count; }

NSString *TAPutObject(NSDictionary *settings, NSDictionary *result, NSDictionary *credentials) {
    if (![settings[@"s3Enabled"] isEqual:@YES]) return @"error.s3Disabled";
    NSString *region = clean(settings[@"s3Region"]), *bucket = clean(settings[@"s3Bucket"]);
    NSString *prefix = clean(settings[@"s3Prefix"]);
    if (region.length > 63 || !matches(region, @"^[a-z]{2,8}(-[a-z0-9]+)+-[0-9]+$") ||
        !matches(bucket, @"^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$") ||
        matches(bucket, @"[.][.]|^[0-9]+([.][0-9]+){3}$|^(xn--|sthree-|amzn-s3-demo-)|(-s3alias|--ol-s3|[.]mrap|--x-s3|--table-s3)$") ||
        [prefix hasPrefix:@"/"] || [prefix containsString:@"\\"] || [prefix containsString:@"://"] ||
        [prefix rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound)
        return @"error.s3Config";
    while ([prefix hasSuffix:@"/"]) prefix = [prefix substringToIndex:prefix.length - 1];
    if (prefix.length) for (NSString *part in [prefix componentsSeparatedByString:@"/"])
        if (!part.length || [part isEqual:@"."] || [part isEqual:@".."]) return @"error.s3Config";
    NSString *file = result[@"outputPath"], *name = file.lastPathComponent;
    NSString *type = @{@"jpg":@"jpeg", @"jpeg":@"jpeg", @"png":@"png", @"webp":@"webp", @"avif":@"avif"}[name.pathExtension.lowercaseString];
    if (!type || [name containsString:@"\\"] || [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound)
        return @"error.s3File";
    NSString *key = prefix.length ? [NSString stringWithFormat:@"%@/%@",prefix,name] : name;
    if ([key lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 1024) return @"error.s3Config";
    NSString *encoded = [key stringByAddingPercentEncodingWithAllowedCharacters:
        [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~/"]];
    NSData *body = snapshot(file, [result[@"outputBytes"] unsignedIntegerValue]);
    if (!body || body.length != [result[@"outputBytes"] unsignedIntegerValue] ||
        ![TASHA256(body) isEqual:result[@"outputFingerprint"]]) return @"error.s3File";
    NSDictionary *creds = credentials ? validatedCredentials(credentials) : readCredentials();
    if (!creds) return @"error.s3Credentials";
    NSString *suffix = [region hasPrefix:@"cn-"] ? @"amazonaws.com.cn" : @"amazonaws.com";
    NSString *url = [NSString stringWithFormat:@"https://s3.%@.%@/%@/%@",region,suffix,bucket,encoded];
    NSString *signer = [@"aws:amz:" stringByAppendingFormat:@"%@:s3", region];
    CURL *curl = curl_easy_init();
    if (!curl) return @"error.s3Upload";
    NSMutableArray *lines = [@[@"If-None-Match: *", [@"Content-Type: image/" stringByAppendingString:type],
                             [@"x-amz-content-sha256: " stringByAppendingString:result[@"outputFingerprint"]]] mutableCopy];
    if (creds[@"sessionToken"]) [lines addObject:[@"x-amz-security-token: " stringByAppendingString:creds[@"sessionToken"]]];
    struct curl_slist *headers = NULL;
    long http = 0;
    CURLcode rc = CURLE_FAILED_INIT;
    for (NSString *line in lines) {
        struct curl_slist *next = curl_slist_append(headers, line.UTF8String);
        if (!next) goto cleanup;
        headers = next;
    }
    // Fail closed when the linked system libcurl lacks SigV4 support.
    if (curl_easy_setopt(curl, CURLOPT_URL, url.UTF8String) ||
        curl_easy_setopt(curl, CURLOPT_AWS_SIGV4, signer.UTF8String) ||
        curl_easy_setopt(curl, CURLOPT_USERNAME, [creds[@"accessKeyId"] UTF8String]) ||
        curl_easy_setopt(curl, CURLOPT_PASSWORD, [creds[@"secretAccessKey"] UTF8String]) ||
        curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headers) ||
        curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, "PUT") ||
        curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t)body.length) ||
        curl_easy_setopt(curl, CURLOPT_POSTFIELDS, body.bytes) ||
        curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, discardResponse) ||
        curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L) ||
        curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 20L) ||
        curl_easy_setopt(curl, CURLOPT_TIMEOUT, 600L)) goto cleanup;
    rc = curl_easy_perform(curl);
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &http);
cleanup:
    curl_easy_cleanup(curl);
    curl_slist_free_all(headers);
    if (http == 412) return @"error.s3ObjectExists";
    if (rc != CURLE_OK || http < 200 || http >= 300) return @"error.s3Upload";
    return [NSString stringWithFormat:@"s3://%@/%@",bucket,encoded];
}

static NSString *nowISO(void) {
    return [NSISO8601DateFormatter stringFromDate:NSDate.date timeZone:[NSTimeZone timeZoneForSecondsFromGMT:0]
                                   formatOptions:NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds];
}

static NSDictionary *identity(id previous) {
    NSBundle *bundle = NSBundle.mainBundle;
    NSMutableDictionary *result = [@{@"appId":bundle.bundleIdentifier ?: @"dev.kuro.tinypng",
        @"version":[bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"",
        @"mode":@"unknown", @"codeHash":NSNull.null, @"requirement":NSNull.null,
        @"changedSinceLastRun":NSNull.null} mutableCopy];
    SecCodeRef code;
    if (SecCodeCopySelf(kSecCSDefaultFlags, &code)) return result;
    CFDictionaryRef ref;
    if (!SecCodeCopySigningInformation(code, kSecCSSigningInformation | kSecCSRequirementInformation, &ref)) {
        NSDictionary *info = CFBridgingRelease(ref);
        NSData *hash = info[(__bridge id)kSecCodeInfoUnique];
        if (hash) result[@"codeHash"] = hexString(hash);
        result[@"mode"] = [info[(__bridge id)kSecCodeInfoFlags] unsignedIntValue] & kSecCodeSignatureAdhoc ?
            @"adhoc" : @"certificate";
        SecRequirementRef req = (__bridge SecRequirementRef)info[(__bridge id)kSecCodeInfoDesignatedRequirement];
        CFStringRef requirement;
        if (req && !SecRequirementCopyString(req, kSecCSDefaultFlags, &requirement)) {
            result[@"requirement"] = CFBridgingRelease(requirement);
            if ([previous isKindOfClass:NSString.class]) result[@"changedSinceLastRun"] = @(![previous isEqual:result[@"requirement"]]);
        }
    }
    CFRelease(code);
    return result;
}

static NSString *setting(UNNotificationSetting value) {
    switch (value) {
        case UNNotificationSettingEnabled: return @"enabled";
        case UNNotificationSettingDisabled: return @"disabled";
        case UNNotificationSettingNotSupported: return @"notSupported";
        default: return @"unknown";
    }
}

static BOOL realDirectory(NSString *path) {
    struct stat st;
    return path.length && !lstat(path.fileSystemRepresentation,&st) && S_ISDIR(st.st_mode);
}

@interface TAServices () <UNUserNotificationCenterDelegate>
@property(nonatomic) NSString *logFile;
@property(nonatomic) NSMutableDictionary *diagnostics;
@property(nonatomic) UNUserNotificationCenter *center;
@property(nonatomic) dispatch_source_t timer;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSMutableDictionary *fingerprints;
@property(nonatomic) NSMutableDictionary *ignored;
@end

@implementation TAServices

- (void)emit:(NSString *)name payload:(id)payload {
    if (self.event) self.event(name, payload);
}

- (void)stopWatch {
    self.generation++;
    if (self.timer) dispatch_source_cancel(self.timer);
    self.timer = nil;
    self.fingerprints = nil;
    self.ignored = nil;
}

- (void)dealloc {
    if (_timer) dispatch_source_cancel(_timer);
}

- (void)accept:(NSString *)path digest:(NSString *)digest generation:(NSUInteger)generation {
    if (self.generation != generation || [self.fingerprints[path] isEqual:digest]) return;
    if (self.busy && self.busy(path)) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400*NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if ([self.ignored[path] isEqual:digest]) [self accept:path digest:digest generation:generation];
        });
        return;
    }
    self.fingerprints[path] = digest;
    [self emit:@"watch" payload:path];
}

- (BOOL)startWatch:(NSString *)path {
    [self stopWatch];
    if (!realDirectory(path) || access(path.fileSystemRepresentation, R_OK | X_OK)) return NO;
    NSUInteger generation = self.generation;
    self.fingerprints = [NSMutableDictionary dictionary];
    self.ignored = [NSMutableDictionary dictionary];
    dispatch_queue_t worker = dispatch_queue_create("tiny.assets.watch", DISPATCH_QUEUE_SERIAL);
    self.timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, worker);
    __block NSDictionary *previous = nil;
    NSMutableDictionary *pending = [NSMutableDictionary dictionary];
    NSSet *extensions = [NSSet setWithArray:@[@"png",@"jpg",@"jpeg",@"webp",@"avif"]];
    __weak typeof(self) weak = self;
    dispatch_source_set_event_handler(self.timer, ^{
        @autoreleasepool {
            if (!realDirectory(path) || access(path.fileSystemRepresentation, R_OK | X_OK)) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (weak.generation != generation) return;
                    [weak stopWatch];
                    [weak emit:@"watchFailed" payload:@"error.watchDirectory"];
                });
                return;
            }
            NSMutableDictionary *next = [NSMutableDictionary dictionary];
            NSDirectoryEnumerator *files = [NSFileManager.defaultManager enumeratorAtURL:[NSURL fileURLWithPath:path]
                includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
            for (NSURL *url in files) @autoreleasepool {
                NSString *file = url.path.stringByStandardizingPath;
                struct stat st;
                if (lstat(file.fileSystemRepresentation, &st) || S_ISLNK(st.st_mode)) {
                    [files skipDescendants];
                    continue;
                }
                if (!S_ISREG(st.st_mode) || ![extensions containsObject:file.pathExtension.lowercaseString] ||
                    matches(file.stringByDeletingPathExtension.lowercaseString, @"-tinified(-[0-9]+)?$")) continue;
                NSArray *stamp = @[@(st.st_ino),@(st.st_size),@(st.st_mtimespec.tv_sec),@(st.st_mtimespec.tv_nsec)];
                next[file] = stamp;
                if (!previous) continue;
                if (![previous[file] isEqual:stamp]) {
                    pending[file] = NSDate.date;
                    continue;
                }
                if (!pending[file] || [pending[file] timeIntervalSinceNow] > -1.5) continue;
                [pending removeObjectForKey:file];
                if (st.st_size > 500000000) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (weak.generation == generation) [weak emit:@"watchFailed" payload:@"error.fileSize"];
                    });
                    continue;
                }
                NSData *data = snapshot(file, st.st_size);
                if (!data || lstat(file.fileSystemRepresentation,&st) ||
                    ![stamp isEqual:@[@(st.st_ino),@(st.st_size),@(st.st_mtimespec.tv_sec),@(st.st_mtimespec.tv_nsec)]]) continue;
                NSString *digest = TASHA256(data);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (weak.generation != generation) return;
                    weak.ignored[file] = digest;
                    [weak accept:file digest:digest generation:generation];
                });
            }
            for (NSString *file in previous) if (!next[file]) {
                [pending removeObjectForKey:file];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (weak.generation != generation) return;
                    [weak.fingerprints removeObjectForKey:file];
                    [weak.ignored removeObjectForKey:file];
                });
            }
            previous = next;
        }
    });
    dispatch_source_set_timer(self.timer, DISPATCH_TIME_NOW, 400*NSEC_PER_MSEC, 20*NSEC_PER_MSEC);
    dispatch_resume(self.timer);
    return YES;
}

- (instancetype)initWithDirectory:(NSString *)directory {
    if (!(self = [super init])) return nil;
    NSString *folder = [directory stringByAppendingPathComponent:@"diagnostics"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:nil];
    _logFile = [folder stringByAppendingPathComponent:@"notifications.json"];
    NSData *data = realDirectory(folder) ? snapshot(_logFile, 1024*1024) : nil;
    id old = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![old isKindOfClass:NSDictionary.class]) old = nil;
    id prior = [old[@"identity"] isKindOfClass:NSDictionary.class] ? old[@"identity"][@"requirement"] : nil;
    NSMutableArray *events = [NSMutableArray array];
    if ([old[@"events"] isKindOfClass:NSArray.class]) for (id event in old[@"events"]) {
        if (events.count >= 199) break;
        if ([event isKindOfClass:NSDictionary.class] && [event[@"action"] isKindOfClass:NSString.class] &&
            [event[@"timestamp"] isKindOfClass:NSString.class] && [event[@"id"] isKindOfClass:NSString.class]) [events addObject:event];
    }
    _diagnostics = [@{@"schemaVersion":@1, @"identity":identity(prior), @"settings":NSNull.null,
        @"checkedAt":NSNull.null, @"events":events} mutableCopy];
    if (NSBundle.mainBundle.bundleIdentifier && [NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) {
        _center = UNUserNotificationCenter.currentNotificationCenter;
        _center.delegate = self;
    }
    [self record:@"startup" fields:@{}];
    [self refresh];
    return self;
}

- (void)record:(NSString *)action fields:(NSDictionary *)fields {
    NSMutableDictionary *event = [fields mutableCopy];
    event[@"action"] = action;
    event[@"timestamp"] = nowISO();
    event[@"id"] = NSUUID.UUID.UUIDString;
    NSMutableArray *events = self.diagnostics[@"events"];
    [events insertObject:event atIndex:0];
    if (events.count > 200) [events removeLastObject];
    NSString *dir = self.logFile.stringByDeletingLastPathComponent;
    if (realDirectory(dir)) {
        NSString *temp = [dir stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSData *data = [NSJSONSerialization dataWithJSONObject:self.diagnostics options:0 error:nil];
        if (data.length && data.length <= 1024*1024 &&
            [NSFileManager.defaultManager createFileAtPath:temp contents:data attributes:@{NSFilePosixPermissions:@0600}]) {
            if (rename(temp.fileSystemRepresentation, self.logFile.fileSystemRepresentation)) unlink(temp.fileSystemRepresentation);
        }
    }
    [self emit:@"notificationDiagnostics" payload:self.diagnostics];
}

- (void)refresh {
    [self.center getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *s) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *authorization = @[@"notDetermined",@"denied",@"authorized",@"provisional",@"ephemeral"];
            NSArray *styles = @[@"none",@"banner",@"alert"];
            NSDictionary *state = @{
                @"authorization":(NSUInteger)s.authorizationStatus < authorization.count ? authorization[s.authorizationStatus] : @"unknown",
                @"alertStyle":(NSUInteger)s.alertStyle < styles.count ? styles[s.alertStyle] : @"unknown",
                @"alert":setting(s.alertSetting), @"sound":setting(s.soundSetting),
                @"notificationCenter":setting(s.notificationCenterSetting),
                @"scheduledDelivery":setting(s.scheduledDeliverySetting), @"timeSensitive":setting(s.timeSensitiveSetting)};
            self.diagnostics[@"settings"] = state;
            self.diagnostics[@"checkedAt"] = nowISO();
            [self record:@"settings" fields:@{@"settings":state}];
        });
    }];
}

- (void)notify:(NSDictionary *)args {
    NSString *identifier = NSUUID.UUID.UUIDString;
    NSDictionary *fields = @{@"notificationId":identifier};
    [self record:@"request" fields:fields];
    [self emit:@"history" payload:@"notificationRequested"];
    if (!self.center) {
        [self record:@"failed" fields:fields];
        [self emit:@"history" payload:@"notificationFailed"];
        return;
    }
    [self.center requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound
        completionHandler:^(BOOL granted, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self refresh];
                if (!granted) {
                    [self record:@"failed" fields:@{@"notificationId":identifier,@"detail":error.localizedDescription ?: @"denied"}];
                    [self emit:@"history" payload:error ? @"notificationFailed" : @"notificationSuppressed"];
                    return;
                }
                UNMutableNotificationContent *content = [UNMutableNotificationContent new];
                content.title = args[@"title"] ?: @"Tiny Assets";
                content.body = args[@"body"] ?: @"";
                content.sound = UNNotificationSound.defaultSound;
                UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:identifier content:content trigger:nil];
                __weak typeof(self) weakSelf = self;
                [self.center addNotificationRequest:request withCompletionHandler:^(NSError *failure) {
                    typeof(self) self = weakSelf;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (failure) {
                            [self record:@"failed" fields:@{@"notificationId":identifier,@"detail":failure.localizedDescription}];
                            [self emit:@"history" payload:@"notificationFailed"];
                            return;
                        }
                        [self record:@"accepted" fields:fields];
                        [self emit:@"history" payload:@"notificationSent"];
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                            [self.center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> *notes) {
                                BOOL present = NO;
                                for (UNNotification *note in notes)
                                    if ([note.request.identifier isEqual:identifier]) present = YES;
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    [self record:present ? @"inNotificationCenter" : @"notInNotificationCenter" fields:fields];
                                });
                            }];
                        });
                    });
                }];
            });
        }];
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
    completionHandler(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList | UNNotificationPresentationOptionSound);
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completionHandler {
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL clicked = [response.actionIdentifier isEqual:UNNotificationDefaultActionIdentifier];
        [self record:clicked ? @"clicked" : @"closed" fields:@{@"notificationId":response.notification.request.identifier}];
        if (clicked) [self emit:@"openMain" payload:NSNull.null];
        completionHandler();
    });
}

- (id)command:(NSString *)command args:(NSDictionary *)args {
    if ([command isEqual:@"startWatch"]) return @([self startWatch:args[@"watchPath"]]);
    if ([command isEqual:@"stopWatch"]) [self stopWatch];
    if ([command isEqual:@"ignore"] && args[@"path"] && args[@"outputFingerprint"]) {
        self.fingerprints[[args[@"path"] stringByStandardizingPath]] = args[@"outputFingerprint"];
    }
    if ([command isEqual:@"hasS3Credentials"])
        return @(SecItemCopyMatching((__bridge CFDictionaryRef)keychainQuery(), NULL) == errSecSuccess);
    if ([command isEqual:@"saveS3Credentials"]) return saveCredentials(args);
    if ([command isEqual:@"upload"]) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSString *value = TAPutObject(args[@"settings"], args[@"result"], args[@"credentials"]);
            dispatch_async(dispatch_get_main_queue(), ^{
                [self emit:@"upload" payload:@{@"id":args[@"id"], [value hasPrefix:@"s3://"] ? @"remoteLocation" : @"error":value}];
            });
        });
    }
    if ([command isEqual:@"getNotificationDiagnostics"]) return self.diagnostics;
    if ([command isEqual:@"refreshNotificationDiagnostics"]) [self refresh];
    if ([command isEqual:@"revealNotificationLogs"])
        [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:self.logFile]]];
    if ([command isEqual:@"openNotificationSettings"])
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.Notifications-Settings.extension"]];
    if ([command isEqual:@"notify"] || [command isEqual:@"testNotification"]) [self notify:args];
    return NSNull.null;
}
@end

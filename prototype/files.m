#import <Foundation/Foundation.h>
#import "tiny.h"
#import "services.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

extern void g_free(void *);

static unsigned extensionCode(NSString *path) {
    return [@{@"png":@1, @"jpg":@2, @"jpeg":@2, @"webp":@3, @"avif":@4}
        [path.pathExtension.lowercaseString] unsignedIntValue];
}

static void collect(NSString *path, NSMutableSet *files, BOOL explicitFile) {
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) || S_ISLNK(st.st_mode)) return;
    if (S_ISDIR(st.st_mode)) {
        for (NSString *entry in [NSFileManager.defaultManager contentsOfDirectoryAtPath:path error:nil]) {
            if (![entry hasPrefix:@"."]) collect([path stringByAppendingPathComponent:entry], files, NO);
        }
    } else if (S_ISREG(st.st_mode) && extensionCode(path) && ![path.lastPathComponent hasPrefix:@"."]) {
        if (!explicitFile && [path.lastPathComponent.stringByDeletingPathExtension
            rangeOfString:@"-tinified(-[0-9]+)?$" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound) return;
        [files addObject:path];
    }
}

NSArray *TAFiles(NSArray *paths) {
    NSMutableSet *files = [NSMutableSet set];
    for (NSString *path in paths) {
        if (![path isKindOfClass:NSString.class] || !path.length) continue;
        collect(path.isAbsolutePath ? path : [NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:path], files, YES);
    }
    return [files.allObjects sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

// Snapshot a regular file without following a substituted final symlink.
static NSData *snapshot(NSString *path, struct stat *st, off_t limit) {
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd == -1) return nil;
    NSMutableData *data = nil;
    if (!fstat(fd, st) && S_ISREG(st->st_mode) && st->st_size > 0 && st->st_size <= limit) {
        data = [NSMutableData dataWithLength:st->st_size];
        for (size_t offset = 0; offset < data.length;) {
            ssize_t count = read(fd, (uint8_t *)data.mutableBytes + offset, data.length - offset);
            if (count < 0 && errno == EINTR) continue;
            if (count <= 0) { data = nil; break; }
            offset += count;
        }
    }
    close(fd);
    return data;
}

extern const uint8_t *ta_open_image(const uint8_t *, size_t, uint64_t *, size_t);
extern void ta_close_image(const uint8_t *);

// Only probe small regular files. The lazy libvips image borrows the input until close.
// This estimates headroom for a second job, not a hard limit on codec allocations.
uint64_t TAJobMemory(NSString *path, NSDictionary *settings) {
    if ([settings[@"overwrite"] boolValue] || [settings[@"s3Enabled"] boolValue]) return UINT64_MAX;
    const uint64_t mib = 1024 * 1024;
    struct stat st = {0};
    __attribute__((objc_precise_lifetime)) NSData *bytes = snapshot(path, &st, 16 * mib);
    if (!bytes) return UINT64_MAX;
    uint64_t info[8] = {0};
    const uint8_t *image = ta_open_image(bytes.bytes, bytes.length, info, 8);
    if (!image) return UINT64_MAX;
    ta_close_image(image);
    uint64_t pixels = info[3] * info[4];
    if (!pixels || pixels >= 8000000) return UINT64_MAX;
    return 128 * mib + 64 * pixels + 2 * bytes.length;
}

static BOOL unchanged(NSString *path, const struct stat *before, NSData *original) {
    struct stat now = {0};
    NSData *current = snapshot(path, &now, before->st_size);
    return current && before->st_dev == now.st_dev && before->st_ino == now.st_ino &&
        before->st_mtimespec.tv_sec == now.st_mtimespec.tv_sec &&
        before->st_mtimespec.tv_nsec == now.st_mtimespec.tv_nsec && [current isEqualToData:original];
}

static NSDictionary *failure(NSString *key) { return @{@"error": key}; }

NSDictionary *TACompress(NSString *path, NSDictionary *settings) {
    unsigned ext = extensionCode(path);
    if (!ext) return failure(@"error.inputFormat");
    struct stat before = {0};
    NSData *input = snapshot(path, &before, 500000000);
    if (!input) return failure(S_ISREG(before.st_mode) ? @"error.fileSize" : @"error.regularFile");
    NSData *options = [NSJSONSerialization dataWithJSONObject:settings options:0 error:nil];
    if (!options) return failure(@"error.invalidSettings");
    uint64_t info[8] = {0};
    // Blood/libvips borrow the input bytes, which must stay live through this call.
    const uint8_t *bytes = ta_encode(input.bytes, input.length, options.bytes, options.length, info, 8);
    if (!bytes) return failure(info[7] == 1 ? @"error.animated" :
                               info[7] == 2 ? @"error.inputFormat" : @"error.compressionFailed");
    NSData *encoded = [[NSData alloc] initWithBytesNoCopy:(void *)bytes length:info[0]
                                   deallocator:^(void *data, NSUInteger length) { g_free(data); }];
    uint64_t mode = ta_write_mode(info, 8, input.length, ext, [settings[@"overwrite"] boolValue] + 2 *
                                  [settings[@"resizeEnabled"] boolValue]);
    if (!mode) return failure(@"error.compressionFailed");
    NSString *output = path;
    if (mode == 1) encoded = input;
    else {
        NSString *directory = path.stringByDeletingLastPathComponent;
        if (mode != 2 && [settings[@"outputDirectory"] isKindOfClass:NSString.class] &&
            [settings[@"outputDirectory"] length]) directory = settings[@"outputDirectory"];
        NSString *temp = [directory stringByAppendingPathComponent:
            [NSString stringWithFormat:@".tiny-png-%@.tmp", NSUUID.UUID.UUIDString]];
        if (![encoded writeToFile:temp options:NSDataWritingWithoutOverwriting error:nil]) return failure(@"error.outputFolder");
        @try {
            if (chmod(temp.fileSystemRepresentation, before.st_mode & 0777)) return failure(@"error.outputFolder");
            if (mode == 2) {
                if (!unchanged(path, &before, input)) return failure(@"error.changedSource");
                if (rename(temp.fileSystemRepresentation, path.fileSystemRepresentation)) return failure(@"error.outputFolder");
            } else {
                NSString *stem = [directory stringByAppendingPathComponent:path.lastPathComponent.stringByDeletingPathExtension];
                BOOL longJPEG = [path.pathExtension.lowercaseString isEqualToString:@"jpeg"];
                output = nil;
                for (unsigned i = 0; i < 100000; ++i) @autoreleasepool {
                    uint8_t suffix[64];
                    size_t count = ta_output_suffix(mode, i, info[5], longJPEG, suffix, sizeof suffix);
                    if (!count) return failure(@"error.compressionFailed");
                    NSString *candidate = [stem stringByAppendingString:[[NSString alloc]
                        initWithBytes:suffix length:count encoding:NSUTF8StringEncoding]];
                    if (!link(temp.fileSystemRepresentation, candidate.fileSystemRepresentation)) { output = candidate; break; }
                    if (errno != EEXIST) return failure(@"error.outputFolder");
                }
                if (!output) return failure(@"error.tooManyNames");
            }
        } @finally { unlink(temp.fileSystemRepresentation); }
    }
    return @{@"source":path, @"outputPath":output, @"originalBytes":@(input.length),
             @"outputBytes":@(encoded.length), @"savedBytes":@((int64_t)input.length - (int64_t)encoded.length),
             @"width":@(info[1]), @"height":@(info[2]), @"skipped":mode == 1 ? @YES : @NO,
             @"outputFingerprint":TASHA256(encoded)};
}

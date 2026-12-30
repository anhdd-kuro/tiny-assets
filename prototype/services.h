#import <Foundation/Foundation.h>

NSString *TAPutObject(NSDictionary *settings, NSDictionary *result, NSDictionary *credentials);
NSString *TASHA256(NSData *data);

@interface TAServices : NSObject
- (instancetype)initWithDirectory:(NSString *)directory;
@property(copy) void (^event)(NSString *event, id payload);
@property(copy) BOOL (^busy)(NSString *path);
// Main thread. Only native code may dispatch upload, notify, ignore, startWatch.
- (id)command:(NSString *)command args:(NSDictionary *)args;
@end

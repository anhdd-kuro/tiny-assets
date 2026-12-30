#import <AppKit/AppKit.h>
#import "services.h"
#import "tiny.h"

extern const CGFloat TABodySize;
enum { TAControlRadius = 8, TACardRadius = 12, TADropRadius = 16 };
NSArray *TAFiles(NSArray *paths);
uint64_t TAJobMemory(NSString *path, NSDictionary *settings);
NSDictionary *TACompress(NSString *path, NSDictionary *settings);
void TASetCorner(NSDictionary *, NSDictionary *, NSDictionary *, NSWindow *, void (^)(NSArray *), void (^)(void));
void TAStopCorner(void);
NSString *TASize(long long bytes);
NSDictionary *TALocale(void);
NSString *Tr(NSString *key);
NSImage *Mascot(NSDictionary *settings);
NSFont *TAFont(CGFloat size, NSFontWeight weight);
NSColor *ComponentColor(NSString *key);
NSColor *Hex(unsigned rgb);
NSButton *Button(NSString *title, NSString *action, id target);
NSTextField *Label(NSString *text, CGFloat size, BOOL bold);
NSDictionary *Preset(NSDictionary *settings);
@interface Tiny : NSObject <NSApplicationDelegate,NSWindowDelegate,NSTextFieldDelegate>
@property NSWindow *window;
@property NSView *preferences;
@property(weak) NSView *windowActions;
@property NSUInteger historyLimit;
@property NSStatusItem *tray;
@property TAServices *services;
@property NSMutableDictionary *settings, *presets, *secrets;
@property NSDictionary *queue, *diagnostics;
@property NSString *pane, *expandedHistoryID, *notice, *directory, *selectedPreset;
@property BOOL running, testing;
@property NSInteger completed, failed, saved;
@property long long savings;
- (void)enqueue:(NSArray *)paths watch:(BOOL)watch;
- (void)dispatch:(NSString *)action values:(NSDictionary *)values;
- (void)pump;
- (void)show;
- (void)changed;
- (void)watch:(BOOL)on;
- (void)persist:(id)value file:(NSString *)name;
@end
@interface Tiny (Views)
- (void)updateHeader:(NSWindow *)window;
- (void)action:(id)sender;
- (void)choose:(NSString *)kind;
- (void)render;
- (void)menu;
@end
@interface Tiny (Settings)
- (void)openSettings;
- (void)closeSettings;
- (void)visitPane:(NSString *)pane;
- (void)settingsView;
- (void)setting:(NSControl *)sender;
@end
@interface DropView : NSVisualEffectView
- (void)acceptDrop:(NSPasteboard *)board;
@end

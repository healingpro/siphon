#import <AppKit/AppKit.h>

@interface SettingsController : NSWindowController
- (instancetype)initWithStatusItem:(NSStatusItem *)status
                     accessibility:(NSMenuItem *)access
                         recording:(NSMenuItem *)record;
- (void)refreshPermissions;
@end

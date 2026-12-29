#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <dlfcn.h>
#import "Settings.h"

typedef NS_ENUM(uint8_t, Action) { Wait, Show, Hide };
extern Action siphon_action(int32_t target, int32_t displayed, uint64_t dwell, uint64_t away);

static id attribute(id element, NSString *name) {
    CFTypeRef value = NULL;
    if (element) AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element,
                                               (__bridge CFStringRef)name, &value);
    return CFBridgingRelease(value);
}

static CGRect boundsOf(id element) {
    id pos = attribute(element, @"AXPosition");
    id size = attribute(element, @"AXSize");
    CGRect frame = CGRectZero;
    if (pos && size) {
        AXValueGetValue((__bridge AXValueRef)pos, kAXValueCGPointType, &frame.origin);
        AXValueGetValue((__bridge AXValueRef)size, kAXValueCGSizeType, &frame.size);
    }
    return frame;
}

// AX and ScreenCaptureKit use a top-left origin on the primary screen.
static NSRunningApplication *dockTarget(NSPoint mouse, NSRect *anchor) {
    CGFloat top = NSMaxY(NSScreen.screens.firstObject.frame);
    static AXUIElementRef system;
    if (!system) {
        system = AXUIElementCreateSystemWide();
        AXUIElementSetMessagingTimeout(system, 0.08);
    }
    AXUIElementRef hit = NULL;
    AXUIElementCopyElementAtPosition(system, mouse.x, top - mouse.y, &hit);
    id item = CFBridgingRelease(hit);
    for (int i = 0; item && i < 3; ++i) {
        if ([attribute(item, @"AXSubrole") isEqual:@"AXApplicationDockItem"]) {
            NSURL *url = attribute(item, @"AXURL");
            if (![url isKindOfClass:NSURL.class]) return nil;
            CGRect frame = boundsOf(item);
            if (CGRectIsEmpty(frame)) return nil;
            frame.origin.y = top - CGRectGetMaxY(frame);
            *anchor = frame;
            for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
                if ([app.bundleURL.path isEqual:url.path]) return app;
            }
            return nil;
        }
        if (![attribute(item, @"AXRole") isEqual:@"AXImage"]) break;
        item = attribute(item, @"AXParent");
    }
    return nil;
}

@interface Tile : NSButton
@property(strong) id windowElement;
@property(strong) NSImageView *thumbnail;
@property(copy) NSString *windowTitle;
@property CGWindowID windowID;
@property CGRect windowFrame;
@end

@implementation Tile
- (NSView *)hitTest:(NSPoint)p { return [super hitTest:p] ? self : nil; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in self.trackingAreas)
        if (area.owner == self) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingActiveAlways | NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect
        owner:self userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)event { self.layer.backgroundColor = [NSColor.controlAccentColor colorWithAlphaComponent:0.35].CGColor; }
- (void)mouseExited:(NSEvent *)event { self.layer.backgroundColor = nil; }
@end

@interface Grid : NSView
@end
@implementation Grid
- (BOOL)isFlipped { return YES; }
@end

static NSTextField *label(NSString *text, NSRect frame, CGFloat size) {
    NSTextField *field = [NSTextField labelWithString:text];
    field.frame = frame;
    field.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    field.maximumNumberOfLines = 1;
    return field;
}

static SCWindow *matchWindow(Tile *tile, NSArray<SCWindow *> *windows, pid_t pid) {
    // The optional AX window ID bridge may be absent on future macOS versions.
    // Fall back only to a unique frame match, preferring an exact title.
    SCWindow *byFrame = nil, *byTitle = nil;
    int frames = 0, titles = 0;
    for (SCWindow *window in windows) {
        if (window.owningApplication.processID != pid || window.windowLayer != 0) continue;
        if (tile.windowID) {
            if (window.windowID == tile.windowID) return window;
            continue;
        }
        if (!CGRectEqualToRect(CGRectIntegral(window.frame), CGRectIntegral(tile.windowFrame))) continue;
        byFrame = window;
        frames++;
        if ([window.title isEqual:tile.windowTitle]) { byTitle = window; titles++; }
    }
    return titles == 1 ? byTitle : frames == 1 ? byFrame : nil;
}

@interface siphon : NSObject <NSApplicationDelegate>
@property(strong) NSStatusItem *status;
@property(strong) NSMenuItem *accessItem, *recordItem;
@property(strong) SettingsController *settings;
@property(strong) NSPanel *panel;
@property(strong) NSRunningApplication *displayed;
@property pid_t candidate;
@property double since, lastInside;
@property NSUInteger generation;

@property BOOL trusted;
@property BOOL requestedRecording;
@property NSPoint lastMouse;
@property double lastProbe;
@end

@implementation siphon
- (void)setupMenu {
    self.status = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    // AppKit saves and restores visibility for this item across launches.
    self.status.autosaveName = @"siphon";
    self.status.button.image = [NSImage imageWithSystemSymbolName:@"rectangle.on.rectangle" accessibilityDescription:@"siphon"];
    NSMenu *menu = [NSMenu new];
    [menu addItemWithTitle:@"Settings…" action:@selector(showSettings:) keyEquivalent:@","].target = self;
    [menu addItem:NSMenuItem.separatorItem];
    self.accessItem = [menu addItemWithTitle:@"Accessibility" action:@selector(access:) keyEquivalent:@""];
    self.accessItem.target = self;
    self.recordItem = [menu addItemWithTitle:@"Screen Recording" action:@selector(record:) keyEquivalent:@""];
    self.recordItem.target = self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Quit siphon" action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    self.status.button.imagePosition = NSImageLeft;
    self.status.menu = menu;

    // The accessory app has no nib to supply standard window and editing shortcuts.
    NSMenu *main = [NSMenu new];
    NSMenu *app = [[NSMenu alloc] initWithTitle:@"siphon"];
    [app addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    [app addItemWithTitle:@"Quit siphon" action:@selector(terminate:) keyEquivalent:@"q"];
    [main addItemWithTitle:@"siphon" action:NULL keyEquivalent:@""].submenu = app;
    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    [main addItemWithTitle:@"Edit" action:NULL keyEquivalent:@""].submenu = edit;
    NSApp.mainMenu = main;
}
- (void)handleLaunch:(NSAppleEventDescriptor *)event {
    BOOL atLogin = event.eventID == kAEOpenApplication &&
        [event paramDescriptorForKeyword:keyAEPropData].enumCodeValue == keyAELaunchedAsLogInItem;
    if (!self.status.visible && !atLogin) [self showSettings:nil];
}
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [self setupMenu];
    [self refresh];
    [self handleLaunch:NSAppleEventManager.sharedAppleEventManager.currentAppleEvent];
    if (!self.trusted) {
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{
            (__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES
        });
    }
    [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer * __unused timer) { [self refresh]; }];
    [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer * __unused timer) { [self tick]; }];
}
- (void)showSettings:(id)sender {
    if (!self.settings)
        self.settings = [[SettingsController alloc] initWithStatusItem:self.status
            accessibility:self.accessItem recording:self.recordItem];
    [self.settings showWindow:sender];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    [self showSettings:nil];
    return NO;
}
- (void)refresh {
    self.trusted = AXIsProcessTrusted();
    self.accessItem.state = self.trusted;
    BOOL recording = CGPreflightScreenCaptureAccess();
    self.recordItem.state = recording;
    if (self.settings.window.visible) [self.settings refreshPermissions];
    self.status.button.toolTip = !self.trusted ? @"siphon needs Accessibility access" :
        !recording ? @"siphon needs Screen Recording for thumbnails" : @"siphon";
    self.status.button.title = self.trusted && recording ? @"" : @"!";
    self.status.length = self.trusted && recording ? NSSquareStatusItemLength : NSVariableStatusItemLength;
    if (self.trusted && !recording && !self.requestedRecording) {
        self.requestedRecording = YES;
        CGRequestScreenCaptureAccess();
    }
    if (!self.trusted && self.displayed) [self dismiss];
}
- (void)access:(id)sender {
    if (!AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES}))
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
}
- (void)record:(id)sender {
    self.requestedRecording = YES;
    if (!CGRequestScreenCaptureAccess())
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"]];
}
- (void)dismiss {
    self.generation++;
    [self.panel orderOut:nil];
    self.panel = nil;
    self.displayed = nil;
}
- (void)tick {
    if (!self.trusted) return;
    NSPoint mouse = NSEvent.mouseLocation;
    double now = NSProcessInfo.processInfo.systemUptime;
    if (self.displayed.terminated || (NSEvent.pressedMouseButtons && !NSPointInRect(mouse, self.panel.frame))) {
        if (self.displayed) [self dismiss];
        self.candidate = 0;
        return;
    }
    if (self.panel && NSPointInRect(mouse, self.panel.frame)) {
        self.lastInside = now;
        self.candidate = 0;
        return;
    }
    // Keep polling through dwell and dismissal, but avoid repeated AX calls
    // when the pointer is parked. Recheck periodically for an auto-hidden Dock.
    if (NSEqualPoints(mouse, self.lastMouse) && self.candidate == self.displayed.processIdentifier &&
        now - self.lastProbe < 0.5) return;
    self.lastProbe = now;
    self.lastMouse = mouse;
    NSScreen *screen = nil;
    for (NSScreen *s in NSScreen.screens)
        if (NSPointInRect(mouse, s.frame)) { screen = s; break; }
    NSRect anchor = NSZeroRect;
    NSRunningApplication *app = nil;
    NSRect f = screen.frame;
    if (screen && (mouse.y < NSMinY(f)+180 || mouse.x < NSMinX(f)+180 || mouse.x > NSMaxX(f)-180))
        app = dockTarget(mouse, &anchor);
    pid_t pid = app.processIdentifier;
    if (pid != self.candidate) { self.candidate = pid; self.since = now; }
    if (pid && pid == self.displayed.processIdentifier) self.lastInside = now;
    switch (siphon_action(pid, self.displayed.processIdentifier,
                          (now-self.since)*1000, (now-self.lastInside)*1000)) {
        case Show:
            [self dismiss];
            self.lastInside = now;
            self.displayed = app;
            [self show:app anchor:anchor screen:screen];
            break;
        case Hide: [self dismiss]; break;
        case Wait: break;
    }
}
- (void)focus:(Tile *)tile {
    NSRunningApplication *app = self.displayed;
    id element = tile.windowElement;
    [self dismiss];
    self.candidate = 0;
    AXUIElementRef window = (__bridge AXUIElementRef)element;
    if ([attribute(element, @"AXMinimized") boolValue])
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute, kCFBooleanFalse);
    [app unhide];
    AXUIElementSetAttributeValue(window, kAXMainAttribute, kCFBooleanTrue);
    [app activateWithOptions:0];
    AXUIElementPerformAction(window, kAXRaiseAction);
}
- (void)show:(NSRunningApplication *)app anchor:(NSRect)anchor screen:(NSScreen *)screen {
    id owner = CFBridgingRelease(AXUIElementCreateApplication(app.processIdentifier));
    AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)owner, 0.2);
    NSMutableArray<Tile *> *tiles = [NSMutableArray array];
    CGError (*getID)(AXUIElementRef, CGWindowID *) = dlsym(RTLD_DEFAULT, "_AXUIElementGetWindow");
    for (id element in attribute(owner, @"AXWindows")) {
        if (![attribute(element, @"AXRole") isEqual:@"AXWindow"]) continue;
        CGRect frame = boundsOf(element);
        if (CGRectIsEmpty(frame)) continue;
        Tile *tile = [Tile new];
        tile.windowElement = element;
        tile.windowFrame = frame;
        tile.windowTitle = attribute(element, @"AXTitle");
        CGWindowID wid = 0;
        if (getID) getID((__bridge AXUIElementRef)element, &wid);
        tile.windowID = wid;
        [tiles addObject:tile];
    }
    if (!tiles.count) return;
    [self present:tiles app:app anchor:anchor screen:screen];
    if (CGPreflightScreenCaptureAccess()) [self capture:tiles pid:app.processIdentifier];
}

- (void)present:(NSArray<Tile *> *)tiles app:(NSRunningApplication *)app
         anchor:(NSRect)anchor screen:(NSScreen *)screen {

    NSRect area = NSInsetRect(screen.visibleFrame, 8, 8);
    NSRect display = screen.frame;
    CGFloat bottom = NSMinY(anchor)-NSMinY(display);
    CGFloat left = NSMinX(anchor)-NSMinX(display), right = NSMaxX(display)-NSMaxX(anchor);
    BOOL side = MIN(left,right) < bottom;
    if (side && left < right) {
        CGFloat x = MAX(NSMinX(area), NSMaxX(anchor)+6);
        area.size.width = NSMaxX(area)-x;
        area.origin.x = x;
    } else if (side) {
        area.size.width = MIN(NSMaxX(area),NSMinX(anchor)-6)-NSMinX(area);
    } else {
        CGFloat y = MAX(NSMinY(area), NSMaxY(anchor)+6);
        area.size.height = NSMaxY(area)-y;
        area.origin.y = y;
    }
    if (area.size.width < 160 || area.size.height < 120) return;
    NSInteger columns = MIN((NSInteger)tiles.count, MAX(1, (NSInteger)((area.size.width-16)/232)));
    NSInteger rows = (tiles.count+columns-1)/columns;
    CGFloat w = MIN(232, area.size.width-16), h = MIN(166, area.size.height-48);
    CGFloat width = columns*w+16, height = MIN(rows*h+48, area.size.height);
    CGFloat x = side ? (left < right ? NSMinX(area) : NSMaxX(area)-width) : NSMidX(anchor)-width/2;
    CGFloat y = side ? NSMidY(anchor)-height/2 : NSMinY(area);
    NSRect rect = NSMakeRect(round(MAX(NSMinX(area),MIN(x,NSMaxX(area)-width))),
                             round(MAX(NSMinY(area),MIN(y,NSMaxY(area)-height))),width,height);
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:rect
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    self.panel = panel;
    panel.level = NSStatusWindowLevel;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    panel.hidesOnDeactivate = NO;
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = YES;
    NSVisualEffectView *glass = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0,0,width,height)];
    glass.material = NSVisualEffectMaterialPopover;
    glass.state = NSVisualEffectStateActive;
    glass.wantsLayer = YES;
    glass.layer.cornerRadius = 16;
    glass.layer.masksToBounds = YES;
    panel.contentView = glass;
    NSImageView *icon = [NSImageView imageViewWithImage:app.icon];
    icon.frame = NSMakeRect(16,height-31,22,22);
    [glass addSubview:icon];
    [glass addSubview:label(app.localizedName ?: @"Windows", NSMakeRect(45,height-30,width-60,19),14)];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(8,8,width-16,height-48)];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    Grid *grid = [[Grid alloc] initWithFrame:NSMakeRect(0,0,columns*w,rows*h)];
    scroll.documentView = grid;
    [glass addSubview:scroll];
    NSInteger i = 0;
    for (Tile *tile in tiles) {
        tile.frame = NSMakeRect(i%columns*w,i/columns*h,w,h);
        tile.bordered = NO;
        tile.title = @"";
        tile.wantsLayer = YES;
        tile.layer.cornerRadius = 10;
        tile.target = self;
        tile.action = @selector(focus:);
        tile.thumbnail = [NSImageView imageViewWithImage:app.icon];
        tile.thumbnail.frame = NSMakeRect(8,30,w-16,h-38);
        tile.thumbnail.imageScaling = NSImageScaleProportionallyDown;
        tile.thumbnail.wantsLayer = YES;
        tile.thumbnail.layer.cornerRadius = 6;
        tile.thumbnail.layer.masksToBounds = YES;
        [tile addSubview:tile.thumbnail];
        NSString *title = tile.windowTitle.length ? tile.windowTitle :
            [NSString stringWithFormat:@"Window %ld", (long)i+1];
        [tile setAccessibilityLabel:title];
        NSTextField *caption = label(title, NSMakeRect(10,7,w-20,17),12);
        caption.alignment = NSTextAlignmentCenter;
        [tile addSubview:caption];
        [grid addSubview:tile];
        i++;
    }
    [panel orderFrontRegardless];
}
- (void)capture:(NSArray<Tile *> *)tiles pid:(pid_t)pid {
    NSUInteger generation = self.generation;
    [SCShareableContent getShareableContentExcludingDesktopWindows:YES onScreenWindowsOnly:NO
        completionHandler:^(SCShareableContent *content, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.generation || error || !content) return;
            for (Tile *tile in tiles) {
                SCWindow *window = matchWindow(tile, content.windows, pid);
                if (!window || CGRectIsEmpty(window.frame)) continue;
                SCContentFilter *filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:window];
                SCStreamConfiguration *config = [SCStreamConfiguration new];
                CGFloat scale = MIN(432/window.frame.size.width, 256/window.frame.size.height);
                config.width = MAX(2,round(window.frame.size.width*scale));
                config.height = MAX(2,round(window.frame.size.height*scale));
                config.showsCursor = NO;
                config.ignoreShadowsSingleWindow = YES;
                [SCScreenshotManager captureImageWithFilter:filter configuration:config
                    completionHandler:^(CGImageRef image, NSError *failure) {
                    if (failure || !image) return;
                    CGImageRetain(image);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (generation == self.generation)
                            tile.thumbnail.image = [[NSImage alloc] initWithCGImage:image size:NSZeroSize];
                        CGImageRelease(image);
                    });
                }];
            }
        });
    }];
}
@end

void siphon_run(void) {
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        [application setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--diagnose"]) {
            printf("Accessibility: %s, Screen Recording: %s\n", AXIsProcessTrusted() ? "yes" : "no",
                   CGPreflightScreenCaptureAccess() ? "yes" : "no");
            return;
        }
        __attribute__((objc_precise_lifetime)) siphon *delegate = [siphon new];
        application.delegate = delegate;
        [application run];
        (void)delegate;
    }
}

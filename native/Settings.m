#import "Settings.h"
#import <ServiceManagement/ServiceManagement.h>

static NSStackView *column(NSArray<NSView *> *views, CGFloat spacing) {
    NSStackView *stack = [NSStackView stackViewWithViews:views];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.distribution = NSStackViewDistributionFill;
    stack.spacing = spacing;
    return stack;
}

static NSStackView *setting(NSString *title, NSTextField *detail, NSControl *control) {
    detail.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    detail.textColor = NSColor.secondaryLabelColor;
    control.accessibilityLabel = title;
    NSStackView *text = column(@[[NSTextField labelWithString:title], detail], 2);
    NSStackView *row = [NSStackView stackViewWithViews:@[text, [NSView new], control]];
    row.distribution = NSStackViewDistributionFill;
    row.identifier = title;
    return row;
}

static NSStackView *category(NSString *title, NSArray<NSStackView *> *rows) {
    NSTextField *heading = [NSTextField labelWithString:title];
    heading.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
    NSStackView *group = column([@[heading] arrayByAddingObjectsFromArray:rows], 12);
    group.identifier = title;
    for (NSView *row in rows)
        [row.widthAnchor constraintEqualToAnchor:group.widthAnchor].active = YES;
    return group;
}

@interface SettingsController () <NSSearchFieldDelegate, NSWindowDelegate>
@property(strong) NSStatusItem *status;
@property(strong) NSMenuItem *access, *record;
@property(strong) NSButton *accessButton, *recordButton;
@property(strong) NSSwitch *login, *hideIcon;
@property(strong) NSTextField *loginDetail, *noResults;
@property(strong) NSSearchField *search;
@property(copy) NSArray<NSStackView *> *categories;
@end

@implementation SettingsController
- (instancetype)initWithStatusItem:(NSStatusItem *)status
                     accessibility:(NSMenuItem *)access
                         recording:(NSMenuItem *)record {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 440, 360)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
        backing:NSBackingStoreBuffered defer:NO];
    self = [super initWithWindow:window];
    if (!self) return nil;
    self.status = status;
    self.access = access;
    self.record = record;
    window.title = @"siphon Settings";
    window.delegate = self;
    window.releasedWhenClosed = NO;
    [window center];

    self.search = [NSSearchField new];
    self.search.placeholderString = @"Search settings";
    self.search.delegate = self;
    window.initialFirstResponder = self.search;

    self.login = [NSSwitch new];
    self.login.target = self;
    self.login.action = @selector(toggleLogin:);
    self.loginDetail = [NSTextField labelWithString:@""];
    self.hideIcon = [NSSwitch new];
    self.hideIcon.target = self;
    self.hideIcon.action = @selector(toggleIcon:);
    self.accessButton = [NSButton buttonWithTitle:@"Allow…" target:access.target action:access.action];
    self.recordButton = [NSButton buttonWithTitle:@"Allow…" target:record.target action:record.action];

    self.categories = @[
        category(@"General", @[
            setting(@"Launch at login", self.loginDetail, self.login),
            setting(@"Hide menu bar icon", [NSTextField labelWithString:@"Open siphon again to return to Settings."], self.hideIcon)
        ]),
        category(@"Permissions", @[
            setting(access.title, [NSTextField labelWithString:@"Detect Dock icons and focus windows."], self.accessButton),
            setting(record.title, [NSTextField labelWithString:@"Show window thumbnails."], self.recordButton)
        ])
    ];
    self.noResults = [NSTextField labelWithString:@"No matching settings"];
    self.noResults.textColor = NSColor.secondaryLabelColor;
    self.noResults.hidden = YES;
    NSStackView *content = column(@[self.search], 20);
    for (NSStackView *group in self.categories) [content addArrangedSubview:group];
    [content addArrangedSubview:self.noResults];
    NSButton *quit = [NSButton buttonWithTitle:@"Quit siphon" target:NSApp action:@selector(terminate:)];
    quit.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *view = window.contentView;
    [view addSubview:content];
    [view addSubview:quit];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:view.topAnchor constant:18],
        [content.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:22],
        [content.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-22],
        [quit.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [quit.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-16]
    ]];
    for (NSView *item in content.arrangedSubviews)
        [item.widthAnchor constraintEqualToAnchor:content.widthAnchor].active = YES;
    return self;
}

- (void)controlTextDidChange:(NSNotification *)notification {
    [self filterSettings];
}

- (void)filterSettings {
    NSString *query = [self.search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL any = NO;
    for (NSStackView *group in self.categories) {
        BOOL all = !query.length || [group.identifier localizedStandardContainsString:query];
        BOOL match = NO;
        for (NSView *row in group.arrangedSubviews) {
            if (!row.identifier) continue; // Category heading
            row.hidden = !all && ![row.identifier localizedStandardContainsString:query];
            if (!row.hidden) match = YES;
        }
        group.hidden = !match;
        if (match) any = YES;
    }
    self.noResults.hidden = any;
}

- (void)showWindow:(id)sender {
    self.search.stringValue = @"";
    [self filterSettings];
    self.hideIcon.state = !self.status.visible;
    [self refreshPermissions];
    [self refreshLogin];
    [NSApp activate];
    [super showWindow:sender];
}

- (void)refreshPermissions {
    self.accessButton.enabled = self.access.state != NSControlStateValueOn;
    self.accessButton.title = self.accessButton.enabled ? @"Allow…" : @"Allowed";
    self.recordButton.enabled = self.record.state != NSControlStateValueOn;
    self.recordButton.title = self.recordButton.enabled ? @"Allow…" : @"Allowed";
}

- (void)toggleIcon:(NSSwitch *)sender {
    self.status.visible = sender.state != NSControlStateValueOn;
}

- (void)windowDidBecomeKey:(NSNotification *)notification {
    [self refreshLogin];
}

- (void)refreshLogin {
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    self.login.state = status == SMAppServiceStatusEnabled;
    self.loginDetail.stringValue = status == SMAppServiceStatusRequiresApproval ?
        @"Allow siphon in System Settings → Login Items." : @"Start siphon automatically when you sign in.";
}

- (void)toggleLogin:(NSSwitch *)sender {
    SMAppService *service = SMAppService.mainAppService;
    BOOL enable = sender.state == NSControlStateValueOn;
    if (enable && service.status == SMAppServiceStatusRequiresApproval) {
        [SMAppService openSystemSettingsLoginItems];
        [self refreshLogin];
        return;
    }
    NSError *error = nil;
    BOOL changed = enable ? [service registerAndReturnError:&error] : [service unregisterAndReturnError:&error];
    [self refreshLogin];
    if (!changed) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Couldn’t change Launch at login";
        alert.informativeText = error.localizedDescription ?: @"Check Login Items in System Settings.";
        [alert beginSheetModalForWindow:self.window completionHandler:nil];
    }
}
@end

#import "../native/siphon.m"
#import "../native/Settings.m"
#include <assert.h>

Action siphon_action(int32_t __unused target, int32_t __unused displayed, uint64_t __unused dwell, uint64_t __unused away) {
    abort();
}

static void search(SettingsController *settings, NSString *query) {
    settings.search.stringValue = query;
    [settings controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification
        object:settings.search]];
}

static void testSettings(siphon *app) {
    app.status.visible = YES;
    [app handleLaunch:nil];
    assert(!app.settings);
    NSMenu *menu = app.status.menu;
    [menu performActionForItemAtIndex:[menu indexOfItemWithTarget:app andAction:@selector(showSettings:)]];
    SettingsController *settings = app.settings;
    assert(settings.window.visible);
    assert(settings.hideIcon.state == NSControlStateValueOff);
    // Never register the test executable for login.
    assert(settings.login.state == (SMAppService.mainAppService.status == SMAppServiceStatusEnabled));

    search(settings, @" PERMISSIONS ");
    assert(settings.login.hiddenOrHasHiddenAncestor);
    assert(!settings.accessButton.hiddenOrHasHiddenAncestor);
    assert(!settings.recordButton.hiddenOrHasHiddenAncestor);
    search(settings, @"menu bar");
    assert(!settings.hideIcon.hiddenOrHasHiddenAncestor);
    assert(settings.login.hiddenOrHasHiddenAncestor);
    assert(settings.recordButton.hiddenOrHasHiddenAncestor);
    search(settings, @"no matches");
    assert(!settings.noResults.hidden);
    search(settings, @"");
    assert(settings.noResults.hidden);
    assert(!settings.login.hiddenOrHasHiddenAncestor);
    assert(!settings.accessButton.hiddenOrHasHiddenAncestor);

    app.accessItem.state = NSControlStateValueOn;
    [settings refreshPermissions];
    assert(!settings.accessButton.enabled && settings.recordButton.enabled);
    [settings.hideIcon performClick:nil];
    assert(!app.status.visible);
    search(settings, @"login");
    [settings close];
    assert(!settings.window.visible);
    assert(![app applicationShouldHandleReopen:NSApp hasVisibleWindows:YES]);
    assert(app.settings == settings && settings.window.visible);
    assert(!settings.search.stringValue.length);
    assert(settings.hideIcon.state == NSControlStateValueOn);
    [settings close];
}

static void testRelaunch(siphon *app) {
    assert(!app.status.visible);
    NSAppleEventDescriptor *login = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass
        eventID:kAEOpenApplication targetDescriptor:nil returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    [login setParamDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:keyAELaunchedAsLogInItem]
        forKeyword:keyAEPropData];
    [app handleLaunch:login];
    assert(!app.settings);
    [app handleLaunch:nil];
    assert(app.settings.window.visible);
    assert(app.settings.hideIcon.state == NSControlStateValueOn);
    [app.settings.hideIcon performClick:nil];
    assert(app.status.visible);
    [app.settings close];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        siphon *app = [siphon new];
        [app setupMenu];
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--relaunch"]) {
            testRelaunch(app);
            puts("Settings persistence and launch behavior passed");
        } else {
            testSettings(app);
            puts("Settings search, permission status and reopen passed");
        }
    }
}

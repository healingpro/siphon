#import "../native/Siphon.m"
#include <assert.h>

// Hover timing is covered by the Blood tests.
Action siphon_action(int32_t __unused target, int32_t __unused displayed, uint64_t __unused dwell, uint64_t __unused away) {
    abort();
}

@interface TestController : Siphon
@property(strong) Tile *clicked;
@end
@implementation TestController
- (void)focus:(Tile *)tile { self.clicked = tile; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        TestController *controller = [TestController new];
        NSScreen *screen = NSScreen.screens.firstObject;
        NSRect f = screen.frame;
        NSRect anchors[] = {
            NSMakeRect(NSMidX(f),NSMinY(f),48,48),
            NSMakeRect(NSMinX(f),NSMidY(f),48,48),
            NSMakeRect(NSMaxX(f)-48,NSMidY(f),48,48)
        };
        for (int edge = 0; edge < 3; ++edge) {
            NSMutableArray<Tile *> *tiles = [NSMutableArray array];
            for (int i = 0; i < (edge == 0 ? 2 : 60); ++i) [tiles addObject:[Tile new]];
            [controller present:tiles app:NSRunningApplication.currentApplication anchor:anchors[edge] screen:screen];
            assert(NSContainsRect(screen.visibleFrame, controller.panel.frame));
            assert(!NSIntersectsRect(anchors[edge], controller.panel.frame));
            Tile *tile = tiles[1];
            NSPoint center = NSMakePoint(NSMidX(tile.frame), NSMidY(tile.frame));
            assert([tile hitTest:center] == tile);
            [tile performClick:nil];
            assert(controller.clicked == tile);
            [controller dismiss];
            assert(!controller.panel);
        }
        puts("Panel positioning and click routing passed");
    }
}

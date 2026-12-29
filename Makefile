APP = build/siphon.app
CONTENTS = $(APP)/Contents
TEST_FLAGS = -fobjc-arc -Wall -Wextra -Werror -framework ServiceManagement -framework AppKit \
             -framework ApplicationServices -framework ScreenCaptureKit -framework CoreGraphics -framework Foundation

.PHONY: app run test
app: $(CONTENTS)/MacOS/siphon

$(CONTENTS)/MacOS/siphon: package.blood $(wildcard *.blood native/*)
	mkdir -p $(CONTENTS)/MacOS
	cp native/Info.plist $(CONTENTS)/
	blood build -o $(CONTENTS)/MacOS/siphon
	codesign --force --sign - $(APP)

run: app
	open $(APP)

test:
	blood test
	blood check
	blood lint
	mkdir -p build
	clang $(TEST_FLAGS) tests/Panel.m native/Settings.m -o build/panel-tests
	build/panel-tests
	clang $(TEST_FLAGS) tests/Settings.m -o build/settings-tests
	build/settings-tests
	build/settings-tests --relaunch

APP = build/Siphon.app
CONTENTS = $(APP)/Contents

.PHONY: app run test
app: $(CONTENTS)/MacOS/Siphon

$(CONTENTS)/MacOS/Siphon: package.blood $(wildcard *.blood native/*)
	mkdir -p $(CONTENTS)/MacOS
	cp native/Info.plist $(CONTENTS)/
	blood build -o $(CONTENTS)/MacOS/Siphon
	codesign --force --sign - $(APP)

run: app
	open $(APP)

test:
	blood test
	blood check
	blood lint
	mkdir -p build
	clang -fobjc-arc -Wall -Wextra -Werror tests/Panel.m -framework AppKit -framework ApplicationServices -framework ScreenCaptureKit -framework CoreGraphics -framework Foundation -o build/panel-tests
	build/panel-tests

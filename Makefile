APP = build/siphon.app
CONTENTS = $(APP)/Contents
BLOOD_SOURCES = $(wildcard *.blood objc/*.blood)
GUI_TEST = BLOOD_NO_VERDICT_CACHE=1 blood test --engine native --show-output

.PHONY: app run test test-live
app: $(CONTENTS)/MacOS/siphon

$(CONTENTS)/MacOS/siphon: $(BLOOD_SOURCES) native/Info.plist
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
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit panels'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit integration'
	SIPHON_GUI=relaunch $(GUI_TEST) -k 'AppKit integration'

# Moves the pointer. Leave the desktop unlocked with two running Dock apps.
test-live:
	SIPHON_LIVE=default $(GUI_TEST) -k 'live Dock'
	SIPHON_LIVE=instant $(GUI_TEST) -k 'live Dock'

APP = build/siphon.app
CONTENTS = $(APP)/Contents
BINARY = $(CONTENTS)/MacOS/siphon
# Watch directories too, so moving or removing a source triggers a rebuild.
BLOOD_SOURCES := $(shell find src objc -type d -o -name '*.blood')
APP_INPUTS := package.blood workspace.blood $(BLOOD_SOURCES) native/Info.plist
GUI_TEST = BLOOD_NO_VERDICT_CACHE=1 blood test --engine native --show-output

.PHONY: app run test test-live test-dock test-spaces test-windows
app: $(BINARY)

# macOS Make 3.81 rounds timestamps to seconds. Catch edits in the same second.
ifneq ($(shell test -f $(BINARY) && find $(APP_INPUTS) -maxdepth 0 -newer $(BINARY) -print -quit),)
.PHONY: $(BINARY)
endif

$(BINARY): $(APP_INPUTS)
	mkdir -p $(CONTENTS)/MacOS
	cp native/Info.plist $(CONTENTS)/
	blood build -o $@
	codesign --force --sign - $(APP)

run: app
	open $(APP)

test:
	blood test
	blood check
	blood lint
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit panels'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit capture'
	$(MAKE) test-windows
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit previews'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit integration'
	SIPHON_GUI=relaunch $(GUI_TEST) -k 'AppKit integration'

test-windows:
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit windows are'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit windows on'

# Moves the pointer and switches Spaces. Each check runs alone because they share both.
# Leave the desktop unlocked with two running Dock apps.
test-live: test-dock test-spaces

# Uses the current Dock settings.
test-dock:
	SIPHON_LIVE=default $(GUI_TEST) -k 'live Dock crossings'
	SIPHON_LIVE=instant $(GUI_TEST) -k 'live Dock crossings'

# This needs a second app, so another test opens windows beside it in its own store slot.
test-spaces:
	SIPHON_LIVE=windows $(GUI_TEST) --slot live-windows -k 'live Space windows' & \
		SIPHON_LIVE=spaces $(GUI_TEST) -k 'live Dock previews'; result=$$?; wait; exit $$result

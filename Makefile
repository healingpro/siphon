APP = build/siphon.app
CONTENTS = $(APP)/Contents
BINARY = $(CONTENTS)/MacOS/siphon
# Watch directories too, so moving or removing a source triggers a rebuild.
BLOOD_SOURCES := $(shell find src objc -type d -o -name '*.blood')
APP_INPUTS := package.blood workspace.blood $(BLOOD_SOURCES) native/Info.plist
GUI_TEST = BLOOD_NO_VERDICT_CACHE=1 blood test --engine native --show-output

.PHONY: app run test test-app test-denied test-live test-dock test-spaces test-windows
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

# Checks the signed bundle and opens Settings from its menu bar item. This starts
# its own copy of siphon and quits only that copy. The terminal needs Accessibility.
APP_TEST = codesign --verify --strict --verbose=2 $(APP) && SIPHON_BUNDLE="$(realpath $(APP))"
test-app: app
	$(APP_TEST) SIPHON_APP=smoke $(GUI_TEST) -k 'signed app opens'

# Needs a session where siphon.app has Accessibility allowed and Screen Recording
# denied, such as a CI runner. It reports what is missing and never changes privacy settings.
test-denied: app
	$(APP_TEST) SIPHON_APP=denied $(GUI_TEST) -k 'denied Screen Recording'

# Moves the pointer and switches Spaces. Each check runs alone because they share both.
# Leave the desktop unlocked with two running Dock apps.
test-live: test-dock test-spaces

# Uses the current Dock settings. Override LIVE_MODES to run one timing mode.
LIVE_MODES ?= default instant
test-dock:
	@for mode in $(LIVE_MODES); do \
		SIPHON_LIVE=$$mode $(GUI_TEST) -k 'live Dock crossings' || exit $$?; \
	done

# This needs a second app, so another test opens windows beside it in its own store slot.
test-spaces:
	SIPHON_LIVE=windows $(GUI_TEST) --slot live-windows -k 'live Space windows' & \
		SIPHON_LIVE=spaces $(GUI_TEST) -k 'live Dock previews'; result=$$?; wait; exit $$result

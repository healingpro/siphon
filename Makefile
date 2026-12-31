APP = build/siphon.app
CONTENTS = $(APP)/Contents
BINARY = $(CONTENTS)/MacOS/siphon
BLOOD_SOURCES := $(shell find src objc -type d -o -name '*.blood')
APP_INPUTS := package.blood package.lock workspace.blood $(BLOOD_SOURCES) native/Info.plist
GUI_TEST = tests/native.sh
# macOS ties permissions to the signature, and an ad-hoc one changes with every build.
# A certificate with this name in the keychain keeps them. See CONTRIBUTING.md.
SIGN_NAME = siphon local signing
SIGN_AS := $(if $(shell security find-certificate -c "$(SIGN_NAME)" 2>/dev/null),$(SIGN_NAME),-)

.PHONY: app run test test-unit test-gui test-app test-denied test-live test-dock test-spaces test-actions test-windows
app: $(BINARY)

# macOS Make 3.81 rounds timestamps to seconds. Catch edits in the same second.
ifneq ($(shell test -f $(BINARY) && find $(APP_INPUTS) -maxdepth 0 -newer $(BINARY) -print -quit),)
.PHONY: $(BINARY)
endif

$(BINARY): $(APP_INPUTS)
	mkdir -p $(CONTENTS)/MacOS
	cp native/Info.plist $(CONTENTS)/
	blood build -o $@
	codesign --force --sign "$(SIGN_AS)" $(APP) || { rm -f $@; exit 1; }

run: app
	open $(APP)

.PHONY: check-pr
check-pr:
	python3 -B tests/conventions.py

.NOTPARALLEL:
.PHONY: test-guards test-portable
test-portable:
	python3 -B tests/conventions.py --test
	python3 -B tests/test_ci.py
	python3 -B tests/test_ci_changes.py
	python3 -B tests/test_workflows.py

test-guards: test-portable
	python3 -B tests/harness/test_run.py
	tests/guards.sh
	tests/native.sh -k 'Spaces guard:'

test-unit: test-guards
	blood test
	blood check
	blood lint

test-gui:
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit widgets'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit panels'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit Option-Tab'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit gesture warnings'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit capture'
	$(MAKE) test-windows
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit actions'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit previews'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit integration'
	SIPHON_GUI=relaunch $(GUI_TEST) -k 'AppKit integration'

test: test-unit test-gui

test-windows:
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit windows are'
	SIPHON_GUI=first $(GUI_TEST) -k 'AppKit windows on'

APP_TEST = codesign --verify --strict --verbose=2 $(APP) && SIPHON_BUNDLE="$(realpath $(APP))"
test-app: app
	$(APP_TEST) SIPHON_APP=smoke $(GUI_TEST) -k 'signed app opens'

test-denied: app
	$(APP_TEST) SIPHON_APP=denied $(GUI_TEST) -k 'denied Screen Recording'

test-live: test-dock test-spaces test-actions

test-dock:
	SIPHON_LIVE=both $(GUI_TEST) -k 'live Dock crossings'

test-spaces:
	SIPHON_LIVE=windows $(GUI_TEST) --slot live-windows -k 'live Space windows' & fixture=$$!; \
		SIPHON_LIVE=spaces $(GUI_TEST) -k 'live Dock previews'; result=$$?; wait "$$fixture" || exit $$?; exit $$result

test-actions:
	active=$$(mktemp) || exit 1; trap 'rm -f "$$active"' EXIT; \
		SIPHON_ACTION_OBSERVER="$$active" SIPHON_LIVE=action-windows $(GUI_TEST) --slot live-windows -k 'live action windows' & fixture=$$!; \
		SIPHON_LIVE=actions $(GUI_TEST) -k 'live preview actions'; result=$$?; \
		rm -f "$$active"; wait "$$fixture" || exit 1; exit $$result

.PHONY: test-switcher
test-switcher:
	SIPHON_NATIVE=first $(GUI_TEST) -k 'live Command-Tab'

.PHONY: test-touch
test-touch:
	SIPHON_TOUCH=first $(GUI_TEST) -k 'live simulated trackpad'

.PHONY: test-click test-preflight test-matrix test-full test-record test-restore
test-click test-preflight test-matrix test-full test-record test-restore:
	python3 -B tests/harness/run.py $(@:test-%=%)

.PHONY: ci-preflight ci-graphical ci-report ci-diagnose
ci-preflight ci-graphical ci-report ci-diagnose:
	python3 -B tests/ci.py $(@:ci-%=%)

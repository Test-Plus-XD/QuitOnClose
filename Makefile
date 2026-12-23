### Build flow: "make install" compiles the application, signs it, copies it to ~/Applications
### and registers it with launchd so that it starts now and at every login.

NAME := QuitOnClose
LABEL := local.quit-on-close
BUNDLE := build/$(NAME).app
APPLICATION := $(HOME)/Applications/$(NAME).app
AGENT := $(HOME)/Library/LaunchAgents/$(LABEL).plist
SETTINGS := $(HOME)/Library/Application Support/$(NAME)
DOMAIN := gui/$(shell id -u)
SHARED_SOURCES := Sources/ExclusionList.swift Sources/CloseDecision.swift Sources/TabSearch.swift
SWIFT_FLAGS := -swift-version 5 -target $(shell uname -m)-apple-macosx13.0
# Use "-" for a local signature, or pass a certificate name to keep Accessibility permission between builds.
SIGNING_IDENTITY ?= -

.PHONY: build test install uninstall clean

# Compiles and signs the application bundle.
build:
	rm -rf "$(BUNDLE)"
	mkdir -p "$(BUNDLE)/Contents/MacOS" "$(BUNDLE)/Contents/Resources"
	swiftc -Osize -whole-module-optimization $(SWIFT_FLAGS) Sources/*.swift -o "$(BUNDLE)/Contents/MacOS/$(NAME)"
	cp Resources/Info.plist "$(BUNDLE)/Contents/Info.plist"
	cp Resources/exclusions.txt "$(BUNDLE)/Contents/Resources/exclusions.txt"
	codesign --force --sign "$(SIGNING_IDENTITY)" "$(BUNDLE)"

# Compiles and runs the checks for the exclusion list, the tab search and the quit decision.
test:
	mkdir -p build
	swiftc $(SWIFT_FLAGS) $(SHARED_SOURCES) Tests/main.swift -o build/tests
	./build/tests

# Installs and starts the application, keeping any exclusion list that already exists.
# A locally signed build invalidates the previous Accessibility entry, so that entry is reset.
install: build
	-launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null
	-pkill -x $(NAME)
	sleep 1
	test "$(SIGNING_IDENTITY)" != "-" || tccutil reset Accessibility $(LABEL)
	mkdir -p "$(HOME)/Applications" "$(HOME)/Library/LaunchAgents" "$(SETTINGS)"
	rm -rf "$(APPLICATION)"
	ditto "$(BUNDLE)" "$(APPLICATION)"
	test -f "$(SETTINGS)/exclusions.txt" || cp Resources/exclusions.txt "$(SETTINGS)/exclusions.txt"
	sed "s|__APPLICATION__|$(APPLICATION)|" Resources/LaunchAgent.plist > "$(AGENT)"
	launchctl bootstrap $(DOMAIN) "$(AGENT)"

# Stops and removes the application, leaving the exclusion list in place.
uninstall:
	-launchctl bootout $(DOMAIN)/$(LABEL)
	rm -f "$(AGENT)"
	rm -rf "$(APPLICATION)"

# Deletes the build output.
clean:
	rm -rf build

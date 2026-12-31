SOURCES := $(wildcard Sources/*/*.swift)
export SWIFT_VERSION := 5
export MACOSX_DEPLOYMENT_TARGET := 15.0
FLAGS := -swift-version $(SWIFT_VERSION) -target $(shell uname -m)-apple-macos$(MACOSX_DEPLOYMENT_TARGET)
APP := .build/SnepShot.app
CONTENTS := $(APP)/Contents
DEST := $(HOME)/Applications/SnepShot.app
SIGN := /bin/sh Tools/Signing.sh
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
BUNDLE := Makefile Tools/Bundle.sh Resources/Info.plist Resources/SnepShot.entitlements .build/Snap.icns

.DELETE_ON_ERROR:
.PHONY: build check install run release

build: $(CONTENTS)/MacOS/SnepShot
	$(SIGN) verify "$(APP)"

$(CONTENTS)/MacOS/SnepShot: $(SOURCES) $(BUNDLE) Tools/Signing.sh
	sh Tools/Bundle.sh "$(APP)" $(shell uname -m)
	$(SIGN) sign "$(APP)"

.build/Snap.icns: Resources/AppIcon.png Tools/Icon.swift
	swift Tools/Icon.swift "$<" .build/Snap.iconset
	iconutil -c icns .build/Snap.iconset -o $@

check:
	swiftc $(FLAGS) -warnings-as-errors -typecheck $(SOURCES)

install: build
	$(SIGN) preflight "$(APP)" "$(DEST)"
	swift Tools/Install.swift "$(APP)" "$(DEST)"
	$(SIGN) compare "$(APP)" "$(DEST)"
	$(LSREGISTER) -u "$(CURDIR)/$(APP)" >/dev/null 2>&1 || true
	$(LSREGISTER) -f "$(DEST)"

run: install
	open "$(DEST)"
	@echo "SnepShot is in your menu bar. Look for the camera icon."

release: $(BUNDLE)
	sh Tools/Bundle.sh .build/release/SnepShot.app arm64 x86_64
	codesign --force --sign - --entitlements Resources/SnepShot.entitlements .build/release/SnepShot.app
	codesign --verify --strict --all-architectures .build/release/SnepShot.app
	ditto -c -k --keepParent --norsrc .build/release/SnepShot.app .build/SnepShot.zip

include Tests/Tests.mk

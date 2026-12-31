TEST_SOURCES := $(filter-out Sources/App/main.swift,$(SOURCES))
COMPILE_TEST := swiftc $(FLAGS) -warnings-as-errors -whole-module-optimization $(TEST_SOURCES)

.PHONY: test
test:
	mkdir -p .build
	swiftc $(FLAGS) -O Sources/Capture/ScrollStitcher.swift Tests/Capture/ScrollCaptureTests.swift -o .build/ScrollTests
	.build/ScrollTests
	mkdir -p .build/NetworkCheck.app/Contents/MacOS
	cp Tests/App/Offline.plist .build/NetworkCheck.app/Contents/Info.plist
	swiftc $(FLAGS) -whole-module-optimization $(TEST_SOURCES) Tests/App/Smoke.swift Tests/App/Offline.swift -o .build/NetworkCheck.app/Contents/MacOS/Offline
	codesign --force --sign - --entitlements Resources/SnepShot.entitlements .build/NetworkCheck.app
	.build/NetworkCheck.app/Contents/MacOS/Offline

.PHONY: test-menu
test-menu:
	mkdir -p .build
	$(COMPILE_TEST) Tests/App/MenuAppearance.swift -o .build/MenuAppearance
	.build/MenuAppearance

.PHONY: test-editor
test-editor:
	mkdir -p .build
	$(COMPILE_TEST) Tests/Editor/EditorMenuActions.swift -o .build/EditorMenuActions
	.build/EditorMenuActions
	$(COMPILE_TEST) Tests/Editor/EditorInteractionTests.swift -o .build/EditorInteractionTests
	.build/EditorInteractionTests
	$(COMPILE_TEST) Tests/Editor/StylePersistence.swift -o .build/StylePersistence
	.build/StylePersistence
	$(COMPILE_TEST) Tests/Editor/EditorCropTests.swift -o .build/EditorCropTests
	.build/EditorCropTests
	$(COMPILE_TEST) Tests/Editor/EditorBackgroundTests.swift -o .build/EditorBackgroundTests
	.build/EditorBackgroundTests

.PHONY: test-capture
test-capture:
	mkdir -p .build
	$(COMPILE_TEST) Tests/Capture/WindowComparison.swift -o .build/WindowComparison
	.build/WindowComparison

.PHONY: test-recording
test-recording:
	mkdir -p .build/Signal.app/Contents/MacOS
	cp Tests/Recording/Signal.plist .build/Signal.app/Contents/Info.plist
	$(COMPILE_TEST) Tests/Recording/RecordingComparison.swift -o .build/RecordingComparison
	cp .build/RecordingComparison .build/Signal.app/Contents/MacOS/Signal
	codesign --force --sign - .build/Signal.app
	.build/RecordingComparison

.PHONY: test-paste
test-paste:
	mkdir -p .build
	$(COMPILE_TEST) Tests/Clipboard/*.swift -o .build/PasteTests
	.build/PasteTests

.PHONY: test-signing
test-signing: build
	@set -eu; folder=$$(mktemp -d); trap 'rm -rf "$$folder"' EXIT; \
	other="$$folder/SnepShot.app"; \
	ditto "$(APP)" "$$other"; \
	swiftc $(FLAGS) -Onone -whole-module-optimization -o "$$other/Contents/MacOS/SnepShot" $(SOURCES); \
	$(SIGN) sign "$$other"; \
	if cmp -s "$(CONTENTS)/MacOS/SnepShot" "$$other/Contents/MacOS/SnepShot"; then echo "Expected different binaries"; exit 1; fi; \
	$(SIGN) compare "$(APP)" "$$other"; \
	echo "PASS two distinct builds satisfy each other's macOS signing requirements"

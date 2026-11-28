APP_NAME := Glance
BUILD_DIR := build
APP := $(BUILD_DIR)/$(APP_NAME).app
SWIFT_FLAGS := -c release --arch arm64 --arch x86_64

VERSION := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
ZIP := $(BUILD_DIR)/$(APP_NAME)-$(VERSION).zip

.PHONY: app run install zip release clean

# Builds a universal (Apple Silicon + Intel), ad-hoc signed .app bundle.
app:
	@swift build $(SWIFT_FLAGS)
	@rm -rf $(APP)
	@mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	@cp Resources/Info.plist $(APP)/Contents/Info.plist
	@cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	@cp "$$(swift build $(SWIFT_FLAGS) --show-bin-path)/$(APP_NAME)" $(APP)/Contents/MacOS/$(APP_NAME)
	@strip -x $(APP)/Contents/MacOS/$(APP_NAME)
	@xattr -cr $(APP)
	@codesign --force --sign - $(APP)
	@echo "Built $(APP)"

# Release zip without extended attributes / AppleDouble files (they break the signature when unzipped).
zip: app
	@rm -f $(ZIP)
	@ditto -c -k --norsrc --noextattr --noqtn --keepParent $(APP) $(ZIP)
	@echo "Built $(ZIP)"
	@shasum -a 256 $(ZIP)

# Tags v$(VERSION), publishes the GitHub release and bumps the Homebrew cask.
release: zip
	@scripts/release.sh $(VERSION) $(ZIP)

run: app
	@pkill -x $(APP_NAME) || true
	@open $(APP)

install: app
	@pkill -x $(APP_NAME) || true
	@rm -rf /Applications/$(APP_NAME).app
	@cp -R $(APP) /Applications/
	@open /Applications/$(APP_NAME).app
	@echo "Installed to /Applications/$(APP_NAME).app"

clean:
	@rm -rf .build $(BUILD_DIR)

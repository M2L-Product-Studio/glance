APP_NAME := Glance
BUILD_DIR := build
APP := $(BUILD_DIR)/$(APP_NAME).app
SWIFT_FLAGS := -c release --arch arm64 --arch x86_64

VERSION := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
ZIP := $(BUILD_DIR)/$(APP_NAME)-$(VERSION).zip

# Signing (see docs/SIGNING.md). Without these, the app is ad-hoc signed and not notarized.
#   DEVELOPER_ID    "Developer ID Application: <Name> (<TEAMID>)", a certificate in your keychain
#   NOTARY_PROFILE  a notarytool keychain profile (xcrun notarytool store-credentials <name> ...)
DEVELOPER_ID ?=
NOTARY_PROFILE ?=
ifneq ($(strip $(DEVELOPER_ID)),)
  CODESIGN := codesign --force --options runtime --timestamp --sign "$(DEVELOPER_ID)"
else
  CODESIGN := codesign --force --sign -
endif

.PHONY: app run install zip notarize release preview clean

# Builds a universal (Apple Silicon + Intel) .app bundle, signed with DEVELOPER_ID or ad-hoc.
app:
	@swift build $(SWIFT_FLAGS)
	@rm -rf $(APP)
	@mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	@cp Resources/Info.plist $(APP)/Contents/Info.plist
	@cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	@cp "$$(swift build $(SWIFT_FLAGS) --show-bin-path)/$(APP_NAME)" $(APP)/Contents/MacOS/$(APP_NAME)
	@strip -x $(APP)/Contents/MacOS/$(APP_NAME)
	@xattr -cr $(APP)
	@$(CODESIGN) $(APP)
	@codesign --verify --deep --strict $(APP)
	@echo "Built $(APP) ($(if $(strip $(DEVELOPER_ID)),signed: $(DEVELOPER_ID),ad-hoc signed))"

# Sends the app to Apple's notary service and staples the ticket. Needs DEVELOPER_ID and NOTARY_PROFILE.
notarize: app
	@if [ -z "$(strip $(DEVELOPER_ID))" ] || [ -z "$(strip $(NOTARY_PROFILE))" ]; then \
		echo "notarize: set DEVELOPER_ID and NOTARY_PROFILE (see docs/SIGNING.md)"; exit 1; fi
	@ditto -c -k --norsrc --noextattr --noqtn --keepParent $(APP) $(BUILD_DIR)/notarize.zip
	@xcrun notarytool submit $(BUILD_DIR)/notarize.zip --keychain-profile "$(NOTARY_PROFILE)" --wait
	@rm -f $(BUILD_DIR)/notarize.zip
	@xcrun stapler staple $(APP)
	@spctl --assess --type execute -vv $(APP)

# Release zip without extended attributes / AppleDouble files (they break the signature when unzipped).
# Notarizes first when NOTARY_PROFILE is set.
zip: $(if $(strip $(NOTARY_PROFILE)),notarize,app)
	@rm -f $(ZIP)
	@ditto -c -k --norsrc --noextattr --noqtn --keepParent $(APP) $(ZIP)
	@echo "Built $(ZIP)"
	@shasum -a 256 $(ZIP)

# Tags v$(VERSION), publishes the GitHub release and bumps the Homebrew cask.
release: zip
	@scripts/release.sh $(VERSION) $(ZIP) $(APP)

run: app
	@pkill -x $(APP_NAME) || true
	@open $(APP)

install: app
	@pkill -x $(APP_NAME) || true
	@rm -rf /Applications/$(APP_NAME).app
	@cp -R $(APP) /Applications/
	@open /Applications/$(APP_NAME).app
	@echo "Installed to /Applications/$(APP_NAME).app"

# Regenerates the README screenshots from the real panel code (illustrative values).
preview:
	@mkdir -p $(BUILD_DIR)/preview
	@cp scripts/render-preview.swift $(BUILD_DIR)/preview/main.swift # top-level code must live in main.swift
	@cd Sources/Glance && swiftc -O -swift-version 5 -target arm64-apple-macos13.0 \
		ProcessMonitor.swift PanelViewController.swift AppRowView.swift StatsView.swift SystemStats.swift \
		../../$(BUILD_DIR)/preview/main.swift -o ../../$(BUILD_DIR)/render-preview
	@$(BUILD_DIR)/render-preview assets

clean:
	@rm -rf .build $(BUILD_DIR)

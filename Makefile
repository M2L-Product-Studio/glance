APP_NAME := Glance
BUILD_DIR := build
APP := $(BUILD_DIR)/$(APP_NAME).app
SWIFT_FLAGS := -c release --arch arm64 --arch x86_64

.PHONY: app run install clean

# Builds a universal (Apple Silicon + Intel), ad-hoc signed .app bundle.
app:
	@swift build $(SWIFT_FLAGS)
	@rm -rf $(APP)
	@mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	@cp Resources/Info.plist $(APP)/Contents/Info.plist
	@cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	@cp "$$(swift build $(SWIFT_FLAGS) --show-bin-path)/$(APP_NAME)" $(APP)/Contents/MacOS/$(APP_NAME)
	@strip -x $(APP)/Contents/MacOS/$(APP_NAME)
	@codesign --force --sign - $(APP)
	@echo "Built $(APP)"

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

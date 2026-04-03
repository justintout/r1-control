PROJECT_DIR = R1Remote
PROJECT = $(PROJECT_DIR)/R1Remote.xcodeproj
SCHEME = R1Remote
CONFIG = Release
BUILD_DIR = build
APP_NAME = R1Remote.app
INSTALL_DIR = /Applications

.PHONY: build install uninstall run clean

build:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIG) \
		-derivedDataPath $(BUILD_DIR) build

install: build
	@echo "Installing $(APP_NAME) to $(INSTALL_DIR)..."
	rm -rf "$(INSTALL_DIR)/$(APP_NAME)"
	cp -R "$(BUILD_DIR)/Build/Products/$(CONFIG)/$(APP_NAME)" "$(INSTALL_DIR)/$(APP_NAME)"
	@echo "Installed. Launch from Applications or Spotlight."
	@echo ""
	@echo "NOTE: Grant these permissions in System Settings > Privacy & Security:"
	@echo "  - Input Monitoring"
	@echo "  - Accessibility"

uninstall:
	rm -rf "$(INSTALL_DIR)/$(APP_NAME)"
	rm -rf ~/Library/Application\ Support/R1Remote
	@echo "Uninstalled R1Remote."

run: build
	"$(BUILD_DIR)/Build/Products/$(CONFIG)/$(APP_NAME)/Contents/MacOS/R1Remote"

clean:
	rm -rf $(BUILD_DIR)

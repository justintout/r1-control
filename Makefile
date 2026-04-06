PROJECT_DIR = R1Remote
PROJECT = $(PROJECT_DIR)/R1Remote.xcodeproj
SCHEME = R1Remote
CONFIG = Release
BUILD_DIR = build
APP_NAME = R1Remote.app
BUNDLE_ID = com.justintout.r1remote
INSTALL_DIR = /Applications

.PHONY: build install uninstall run clean

build:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIG) \
		-derivedDataPath $(BUILD_DIR) build

install: build
	@echo "Resetting TCC permissions for $(BUNDLE_ID)..."
	-@killall $(SCHEME) 2>/dev/null || true
	-tccutil reset Accessibility $(BUNDLE_ID)
	-tccutil reset ListenEvent $(BUNDLE_ID)
	@echo "Installing $(APP_NAME) to $(INSTALL_DIR)..."
	rm -rf "$(INSTALL_DIR)/$(APP_NAME)"
	cp -R "$(BUILD_DIR)/Build/Products/$(CONFIG)/$(APP_NAME)" "$(INSTALL_DIR)/$(APP_NAME)"
	@echo "Installed. Launch from Applications or Spotlight."
	@echo "Permissions have been reset — you will be prompted to grant them on launch."

uninstall:
	rm -rf "$(INSTALL_DIR)/$(APP_NAME)"
	rm -rf ~/Library/Application\ Support/R1Remote
	@echo "Uninstalled R1Remote."

run: build
	"$(BUILD_DIR)/Build/Products/$(CONFIG)/$(APP_NAME)/Contents/MacOS/R1Remote"

clean:
	rm -rf $(BUILD_DIR)

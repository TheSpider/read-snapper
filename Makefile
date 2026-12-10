APP_NAME  := ReadSnapper
BUILD_DIR := build
APP       := $(BUILD_DIR)/$(APP_NAME).app
BIN       := .build/arm64-apple-macosx/release/$(APP_NAME)
CERT_NAME := ReadSnapper Dev
# Sign with the local self-signed cert if present (keeps the Screen Recording
# permission across rebuilds); otherwise fall back to ad-hoc signing.
IDENTITY  := $(shell security find-certificate -c "$(CERT_NAME)" >/dev/null 2>&1 && echo "$(CERT_NAME)" || echo "-")

.PHONY: all build app run install cert icon clean

all: app

build:
	swift build -c release --arch arm64

app: build
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$(BIN)" "$(APP)/Contents/MacOS/$(APP_NAME)"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$(APP)/Contents/Resources/" || true
	codesign --force --sign "$(IDENTITY)" --identifier com.readsnapper.app "$(APP)"
	@echo "Built $(APP) (signed with: $(IDENTITY))"

run: app
	-pkill -x $(APP_NAME); sleep 0.3
	open "$(APP)"

install: app
	-pkill -x $(APP_NAME); sleep 0.3
	rm -rf "/Applications/$(APP_NAME).app"
	cp -R "$(APP)" /Applications/
	open "/Applications/$(APP_NAME).app"

cert:
	./scripts/make-dev-cert.sh

icon:
	swift scripts/make-icon.swift Resources/AppIcon.icns

clean:
	rm -rf .build $(BUILD_DIR)

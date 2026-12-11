APP_NAME  := ReadSnapper
BUNDLE_ID := com.readsnapper.app
BUILD_DIR := build
APP       := $(BUILD_DIR)/$(APP_NAME).app
VERSION   := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
DMG       := $(BUILD_DIR)/$(APP_NAME)-$(VERSION).dmg

# Local dev builds: sign with the self-signed "ReadSnapper Dev" cert if present (keeps
# the Screen Recording permission across rebuilds), otherwise ad-hoc.
CERT_NAME := ReadSnapper Dev
DEV_IDENTITY := $(shell security find-certificate -c "$(CERT_NAME)" >/dev/null 2>&1 && echo "$(CERT_NAME)" || echo "-")

# Releases: Developer ID Application cert (auto-detected; override with SIGN_ID=...).
SIGN_ID ?= $(shell security find-identity -v -p codesigning | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"')
# notarytool keychain profile (create once with `xcrun notarytool store-credentials ReadSnapper ...`).
NOTARY_PROFILE ?= ReadSnapper

.PHONY: all build app run install release dmg notarize notes publish cert icon clean

all: app

# ---------- Local development (Apple Silicon only, fast) ----------

build:
	swift build -c release --arch arm64

app: build
	$(call bundle,.build/arm64-apple-macosx/release/$(APP_NAME))
	codesign --force --sign "$(DEV_IDENTITY)" --identifier $(BUNDLE_ID) "$(APP)"
	@echo "Built $(APP) (signed with: $(DEV_IDENTITY))"

run: app
	-pkill -x $(APP_NAME); sleep 0.3
	open "$(APP)"

install: app
	-pkill -x $(APP_NAME); sleep 0.3
	rm -rf "/Applications/$(APP_NAME).app"
	cp -R "$(APP)" /Applications/
	open "/Applications/$(APP_NAME).app"

# ---------- Distribution (universal, Developer ID, notarized) ----------

release:
	@test -n "$(SIGN_ID)" || { echo "No 'Developer ID Application' certificate found. See README → Releasing."; exit 1; }
	swift build -c release --arch arm64 --arch x86_64
	$(call bundle,.build/apple/Products/Release/$(APP_NAME))
	codesign --force --options runtime --timestamp --sign "$(SIGN_ID)" --identifier $(BUNDLE_ID) "$(APP)"
	codesign --verify --strict --verbose=2 "$(APP)"
	@echo "Signed $(APP) with: $(SIGN_ID)"

dmg: release
	rm -rf "$(BUILD_DIR)/dmg" "$(DMG)"
	mkdir -p "$(BUILD_DIR)/dmg"
	cp -R "$(APP)" "$(BUILD_DIR)/dmg/"
	ln -s /Applications "$(BUILD_DIR)/dmg/Applications"
	hdiutil create -quiet -volname "$(APP_NAME)" -srcfolder "$(BUILD_DIR)/dmg" -ov -format UDZO "$(DMG)"
	codesign --force --timestamp --sign "$(SIGN_ID)" "$(DMG)"
	rm -rf "$(BUILD_DIR)/dmg"
	@echo "Created $(DMG)"

notarize: dmg
	xcrun notarytool submit "$(DMG)" --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple "$(DMG)"
	spctl --assess --type open --context context:primary-signature --verbose "$(DMG)"
	@echo "Notarized and stapled: $(DMG)"

# ---------- Helpers ----------

cert:
	./scripts/make-dev-cert.sh

icon:
	swift scripts/make-icon.swift Resources/AppIcon.icns

clean:
	rm -rf .build $(BUILD_DIR)

# $(call bundle,<binary>) assembles $(APP) around the given executable.
define bundle
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$(1)" "$(APP)/Contents/MacOS/$(APP_NAME)"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(APP)/Contents/Resources/"
endef

# ---------- Publishing (requires the GitHub CLI, `gh`) ----------

TAG := v$(VERSION)

# Extracts this version's section from CHANGELOG.md as release notes.
notes:
	@awk '/^## \[$(VERSION)\]/{f=1;next} /^## \[/{f=0} /^\[.*\]: /{f=0} f' CHANGELOG.md

publish:
	@test -f "$(DMG)" || { echo "$(DMG) not found; run 'make notarize' first."; exit 1; }
	@xcrun stapler validate "$(DMG)" >/dev/null || { echo "$(DMG) is not notarized; run 'make notarize'."; exit 1; }
	@grep -q '^## \[$(VERSION)\]' CHANGELOG.md || { echo "Add a [$(VERSION)] section to CHANGELOG.md first."; exit 1; }
	@test -z "$$(git status --porcelain)" || { echo "Commit your changes first."; exit 1; }
	git tag -a "$(TAG)" -m "ReadSnapper $(VERSION)"
	git push origin "$(TAG)"
	$(MAKE) -s notes > "$(BUILD_DIR)/release-notes.md"
	gh release create "$(TAG)" "$(DMG)" --title "ReadSnapper $(VERSION)" --notes-file "$(BUILD_DIR)/release-notes.md"

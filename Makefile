CONFIG ?= release
APP := build/Liana.app
IDENTITY ?= $(shell security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ {print $$2}' | sort | head -1)

.PHONY: app run test install icon clean

app:
	swift build -c $(CONFIG)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp Resources/AppIcon.icns Resources/Assets.car $(APP)/Contents/Resources/
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp "$$(swift build -c $(CONFIG) --show-bin-path)/Liana" $(APP)/Contents/MacOS/Liana
	codesign --force --sign "$(or $(IDENTITY),-)" $(APP)

run: app
	-pkill -x Liana && while pgrep -qx Liana; do sleep 0.2; done
	open $(APP)

test:
	swift test

install: app
	-pkill -x Liana && while pgrep -qx Liana; do sleep 0.2; done
	rm -rf /Applications/Liana.app
	cp -R $(APP) /Applications/Liana.app
	open /Applications/Liana.app

icon:
	mkdir -p build
	xcrun actool $(CURDIR)/Resources/AppIcon.icon --compile $(CURDIR)/Resources --app-icon AppIcon --platform macosx \
		--minimum-deployment-target 15.0 --output-partial-info-plist $(CURDIR)/build/icon.plist

clean:
	rm -rf .build build

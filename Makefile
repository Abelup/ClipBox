APP := build/ClipBox.app
SWIFT := $(wildcard menubar/*.swift)
LIB := $(filter-out menubar/main.swift,$(SWIFT))

.PHONY: all test
all:
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	swiftc -O $(SWIFT) -o $(APP)/Contents/MacOS/ClipBoxMenu
	cp Info.plist $(APP)/Contents/
	cp menubar/artwork/ClipBox.icns $(APP)/Contents/Resources/AppIcon.icns
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)

test:
	mkdir -p build
	swiftc menubar/ClipStore.swift tests/SearchTest.swift -o build/SearchTest
	build/SearchTest
	swiftc $(LIB) tests/HistoryTest.swift -o build/HistoryTest
	build/HistoryTest
	swiftc $(LIB) tests/PanelTest.swift -o build/PanelTest
	build/PanelTest build

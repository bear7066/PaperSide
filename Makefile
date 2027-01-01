SHELL := /bin/bash
SWIFTC := xcrun swiftc -swift-version 5 -module-cache-path .build/modules
CORE := Paper.swift Agent.swift Commands.swift Library.swift Markdown.swift
APP := PaperSide.app
export MACOSX_DEPLOYMENT_TARGET := 14.0

.PHONY: all run test clean
all: $(APP)/Contents/_CodeSignature/CodeResources

.build/PaperSide: $(CORE) App.swift Sidebar.swift
	mkdir -p .build/modules
	$(SWIFTC) -O $^ -o $@

.build/PaperSide.icns: Icon.swift
	mkdir -p .build/modules .build/Icon.iconset
	$(SWIFTC) $< -o .build/Icon
	.build/Icon

$(APP)/Contents/_CodeSignature/CodeResources: .build/PaperSide .build/PaperSide.icns Info.plist
	mkdir -p $(APP)/Contents/{MacOS,Resources}
	cp Info.plist $(APP)/Contents/
	cp .build/PaperSide $(APP)/Contents/MacOS/
	cp .build/PaperSide.icns $(APP)/Contents/Resources/
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)

run: all
	open $(APP)

test: $(CORE) Checks.swift
	mkdir -p .build/modules
	cp Checks.swift .build/main.swift
	$(SWIFTC) $(CORE) .build/main.swift -o .build/checks
	.build/checks

clean:
	rm -rf .build $(APP)

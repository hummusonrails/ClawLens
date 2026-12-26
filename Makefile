SHELL := /bin/sh
OUT := .build/Local

.PHONY: help check docs reader ios simulator bridge interop sdk
help:
	@echo "make docs        Check local guide links and image descriptions"
	@echo "make reader      Swift reading, import and request checks on macOS"
	@echo "make ios         Build for iPhone Simulator"
	@echo "make simulator   Run app and UI tests on a new disposable simulator"
	@echo "make bridge      Run the optional Go bridge's tests and vet"
	@echo "make sdk         Add the pinned Even SDK to the next local bridge build"
	@echo "make check       Run the five checks above"
	@echo "make interop     Test the app and bridge together on a disposable simulator"

check: docs reader ios simulator bridge

docs:
	python3 -B Tools/Links.py

reader:
	mkdir -p $(OUT)
	xcrun swiftc -j 2 ClawLens/Reading.swift ClawLens/EPUB.swift ClawLens/Gateway.swift \
		ClawLens/ToolCatalog.swift ClawLens/Workspace.swift ClawLens/Companion.swift \
		ClawLens/BoardPayload.swift Tools/Checks.swift -o $(OUT)/reader
	python3 -B Tools/checks.py $(OUT)/reader

ios:
	xcodebuild -jobs 2 -project ClawLens.xcodeproj -scheme ClawLens -configuration Debug \
		-destination 'generic/platform=iOS Simulator' -derivedDataPath $(OUT)/DerivedData build

simulator:
	python3 -B Tools/Simulator.py

interop:
	python3 -B Tools/Interop.py

sdk:
	python3 -B Tools/EvenSDK.py

bridge:
	go -C Bridge test -race -p=2 -count=1 ./...
	go -C Bridge vet ./...

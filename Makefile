# Bonk Board. `make` lists the targets.
SIM ?= $(shell xcrun simctl list devices available | grep -m1 'iPhone Duo' | sed -E 's/.*\(([-0-9A-F]{36})\).*/\1/')
OUT ?= build
BUNDLE = net.hollandcloud.bonkboard
# A folder of short audio files (m4a, mp3 or wav) to make sample buttons from; the first 18 are used.
SEED_AUDIO ?= samples
BUILD_NUMBER ?= $(shell date +%Y%m%d).01
XC = xcodebuild -project BonkBoard.xcodeproj -scheme BonkBoard -derivedDataPath $(OUT)/DerivedData

help:
	@echo "make project      regenerate BonkBoard.xcodeproj from project.yml"
	@echo "make test         unit tests on the simulator (SIM=<udid>, default: an iPhone Duo)"
	@echo "make ui-test      seed the simulator with sample buttons, then run the UI tests"
	@echo "make testflight   archive and upload (BUILD_NUMBER=YYYYMMDD.NN, must go up each time)"

project:
	xcodegen generate

test: project
	$(XC) test -destination 'id=$(SIM)' -only-testing:BonkBoardTests CODE_SIGNING_ALLOWED=NO

ui-test: project
	$(XC) build-for-testing -destination 'id=$(SIM)' CODE_SIGNING_ALLOWED=NO
	xcrun simctl bootstatus $(SIM) -b
	xcrun simctl install $(SIM) $(OUT)/DerivedData/Build/Products/Debug-iphonesimulator/BonkBoard.app
	python3 -I scripts/seed-simulator.py "$$(xcrun simctl get_app_container $(SIM) $(BUNDLE) data)/Documents" "$(SEED_AUDIO)"
	rm -rf $(OUT)/ui.xcresult
	$(XC) test-without-building -destination 'id=$(SIM)' -only-testing:BonkBoardUITests -resultBundlePath $(OUT)/ui.xcresult

testflight: project
	rm -rf $(OUT)/BonkBoard.xcarchive $(OUT)/testflight
	$(XC) archive -configuration Release -destination 'generic/platform=iOS' -archivePath $(OUT)/BonkBoard.xcarchive \
		-allowProvisioningUpdates CURRENT_PROJECT_VERSION=$(BUILD_NUMBER)
	xcodebuild -exportArchive -archivePath $(OUT)/BonkBoard.xcarchive -exportOptionsPlist ExportOptions-TestFlight.plist \
		-exportPath $(OUT)/testflight -allowProvisioningUpdates

.PHONY: help project test ui-test testflight

# App Store screenshots: a 6.9-inch iPhone and a 13-inch iPad, neutral sample buttons, 9:41 on the clock.
store-shots: project
	scripts/store-shots.sh "$(OUT)" "$(BUNDLE)" "$(SEED_AUDIO)"
.PHONY: store-shots

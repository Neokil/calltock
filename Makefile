.PHONY: build icon package run check ui-test clean

build:
	swift build --product CallTock

icon:
	./Scripts/build-icon.sh

package: icon build
	./Scripts/package-app.sh

run: package
	./Scripts/run.sh

check: build
	plutil -lint Packaging/Info.plist

ui-test:
	./Scripts/test-ui.sh

clean:
	swift package clean

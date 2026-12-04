.PHONY: build icon package run check clean

build:
	swift build --product CallTock

icon:
	./Scripts/build-icon.sh

package: build
	./Scripts/package-app.sh

run: package
	./Scripts/run.sh

check: build
	plutil -lint Packaging/Info.plist

clean:
	swift package clean

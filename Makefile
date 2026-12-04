.PHONY: build package run check clean

build:
	swift build --product CallTock

package: build
	./Scripts/package-app.sh

run: package
	./Scripts/run.sh

check: build
	plutil -lint Packaging/Info.plist

clean:
	swift package clean

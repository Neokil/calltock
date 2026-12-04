.PHONY: build package run check clean

build:
	swift build --product CallTock

package:
	./Scripts/package-app.sh

run:
	./Scripts/run.sh

check: build
	plutil -lint Packaging/Info.plist

clean:
	swift package clean

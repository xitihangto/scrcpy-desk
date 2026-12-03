.PHONY: fetch build run clean

fetch:
	scripts/fetch-scrcpy.sh

build:
	scripts/build.sh

run: build
	open dist/ScrcpyDesk.app

clean:
	rm -rf dist build

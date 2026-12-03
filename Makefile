.PHONY: fetch build run install uninstall clean

fetch:
	scripts/fetch-scrcpy.sh

build:
	scripts/build.sh

run: build
	open dist/ScrcpyDesk.app

install: build
	scripts/install.sh

uninstall:
	rm -rf "/Applications/ScrcpyDesk.app" "$$HOME/Applications/ScrcpyDesk.app"
	@echo "已卸载"

clean:
	rm -rf dist build

.PHONY: build run selftest snapshot icon clean fetch-7zz

ARCHIVE ?= -
OUT ?= snapshot.png

build:
	./build.sh

run: build
	open dist/7ZipGUI.app

selftest:
	ZIP7_7ZZ_PATH=$(CURDIR)/Resources/bin/7zz ./build/bin/7ZipGUI --selftest

snapshot:
	ZIP7_7ZZ_PATH=$(CURDIR)/Resources/bin/7zz ./build/bin/7ZipGUI --snapshot "$(ARCHIVE)" "$(OUT)"

icon:
	swift scripts/make-icon.swift Resources/AppIcon.icns

fetch-7zz:
	./scripts/fetch-7zz.sh

clean:
	rm -rf build dist

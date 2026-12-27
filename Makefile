.PHONY: build run test selftest snapshot snapshots lint install icon clean fetch-7zz

ARCHIVE ?= -
OUT ?= snapshot.png
ROOT := $(CURDIR)
TEST_BIN := ./build/bin/7ZipGUI-tests
TEST_ENV := ZIP7_7ZZ_PATH=$(ROOT)/Resources/bin/7zz ZIP7_PROJECT_ROOT=$(ROOT)

build:
	./build.sh

run: build
	open dist/7ZipGUI.app

# 运行独立测试二进制（不编入正式 App），新增/修改代码后先跑这个
test: build
	$(TEST_ENV) $(TEST_BIN) --selftest

selftest: test

# 离屏渲染界面截图（需要先 build；用于人工目检或视觉回归）
snapshot: build
	$(TEST_ENV) $(TEST_BIN) --snapshot "$(ARCHIVE)" "$(OUT)"

snapshots: build
	mkdir -p build/snapshots
	$(TEST_ENV) $(TEST_BIN) --snapshot - build/snapshots/welcome.png
	$(TEST_ENV) $(TEST_BIN) --snapshot --compress-dialog build/snapshots/compress.png
	$(TEST_ENV) $(TEST_BIN) --snapshot --extract-dialog build/snapshots/extract.png
	$(TEST_ENV) $(TEST_BIN) --snapshot --settings build/snapshots/settings.png
	$(TEST_ENV) $(TEST_BIN) --snapshot --file-types build/snapshots/file-types.png
	$(TEST_ENV) $(TEST_BIN) --snapshot --shortcuts build/snapshots/shortcuts.png

# 校验 plist / entitlements 语法与内置 7zz 哈希（CI 与提交前检查）
lint:
	plutil -lint Resources/Info.plist Sources/FinderExtension/Info.plist Sources/QuickLookExtension/Info.plist
	plutil -lint Sources/FinderExtension/FinderExtension.entitlements Sources/QuickLookExtension/QuickLookExtension.entitlements
	shasum -a 256 -c resources-7zz.sha256

install: build
	./scripts/install.sh

icon:
	swift scripts/make-icon.swift Resources/AppIcon.icns

fetch-7zz:
	./scripts/fetch-7zz.sh

clean:
	rm -rf build dist

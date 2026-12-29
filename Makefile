SILK ?= $(HOME)/.silk/bin/silk
APP ?= FullSilk.app
RES := $(APP)/Contents/Resources
BUILD := .build

SILK_SRCS := $(wildcard src/*.silk)
OBJC_SRCS := $(wildcard macos/*.m)
OBJC_OBJS := $(patsubst macos/%.m,$(BUILD)/objc/%.o,$(OBJC_SRCS))

OBJC_FLAGS := -fobjc-arc -O2 -mmacosx-version-min=15.0 -Imacos -Wall -Wno-unused-function
FRAMEWORKS := -framework AppKit -framework Foundation -framework QuartzCore -framework CoreGraphics -framework ImageIO -framework UniformTypeIdentifiers -lcompression

.PHONY: all build run test test-silk clean

all: build

$(BUILD)/objc/%.o: macos/%.m macos/bridge.h macos/host_shared.h
	@mkdir -p $(dir $@)
	clang -c $(OBJC_FLAGS) $< -o $@

$(BUILD)/FullSilk: $(SILK_SRCS) $(OBJC_OBJS)
	@mkdir -p $(BUILD)
	$(SILK) --root src -O2 -o $@ src/main.silk $(OBJC_OBJS) $(FRAMEWORKS)

$(BUILD)/icon-output/Assets.car: resources/fullsilk-icon.png resources/icons/icon.json resources/icon.py
	python3 resources/icon.py

$(BUILD)/Themes.xz $(BUILD)/Languages.xz $(BUILD)/Licenses.zip: resources/pack.py resources/icons/languages.json resources/gallery/*.json
	python3 resources/pack.py

build: $(BUILD)/FullSilk $(BUILD)/icon-output/Assets.car $(BUILD)/Themes.xz $(BUILD)/Languages.xz $(BUILD)/Licenses.zip Info.plist resources/themes/*.json
	rm -rf SilkBleed.app FullBleed.app bin/silkbleed bin/fullbleed
	mkdir -p $(APP)/Contents/MacOS $(RES) bin
	cp Info.plist $(APP)/Contents/
	cp $(BUILD)/FullSilk $(APP)/Contents/MacOS/FullSilk.new
	mv $(APP)/Contents/MacOS/FullSilk.new $(APP)/Contents/MacOS/FullSilk
	cp $(BUILD)/Licenses.zip $(BUILD)/Languages.xz $(BUILD)/Themes.xz $(BUILD)/icon-output/Assets.car resources/themes/*.json $(RES)/
	ln -sfn ../MacOS/FullSilk $(RES)/fullsilk
	ln -sfn ../$(APP)/Contents/MacOS/FullSilk bin/fullsilk
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)

run: build
	open $(APP)

test-silk:
	$(SILK) test --root src src/tests.silk

test: test-silk build
	python3 tests/verify_cli_mcp.py

clean:
	rm -rf $(BUILD) $(APP) SilkBleed.app FullBleed.app bin/fullsilk bin/silkbleed bin/fullbleed .silk-cache

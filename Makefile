APP       := GoGo
VERSION    = $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
UNIVERSAL := --arch arm64 --arch x86_64

.PHONY: build test universal app icon install run dist clean quit

build:
	swift build -c release

test:
	swift test

# Binário universal (Apple Silicon + Intel) para distribuir a outros Macs.
universal:
	swift build -c release $(UNIVERSAL)

icon:
	swift Scripts/make-icon.swift build/icon Resources/AppIcon.icns

# O caminho do binário muda conforme a versão do SwiftPM, por isso --show-bin-path.
app: build
	Scripts/bundle.sh "$$(swift build -c release --show-bin-path)/$(APP)" build/$(APP).app

# Encerra o app e espera ele sair; abrir a versão nova antes disso falha.
quit:
	@pkill -x $(APP) || true
	@for i in $$(seq 50); do pgrep -x $(APP) >/dev/null || break; sleep 0.1; done

install: build
	@$(MAKE) quit
	Scripts/bundle.sh "$$(swift build -c release --show-bin-path)/$(APP)" /Applications/$(APP).app
	open /Applications/$(APP).app

run: app
	@$(MAKE) quit
	open build/$(APP).app

dist: universal
	Scripts/dist.sh "$$(swift build -c release $(UNIVERSAL) --show-bin-path)/$(APP)" $(VERSION)

clean:
	rm -rf build .build dist

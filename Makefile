.DEFAULT_GOAL := help
.PHONY: help build run kill test install-cli uninstall-cli coverage docs-screenshots dmg release revoke clean

APP_NAME  ?= $(shell bash -c 'source ./scripts/config.sh && echo "$$APP_NAME"')
BUNDLE_ID ?= $(shell bash -c 'source ./scripts/config.sh && echo "$$BUNDLE_ID"')
APP_BUNDLE := build/$(APP_NAME).app
APP       ?= /Applications/$(APP_NAME).app
BIN_DIR   ?= /usr/local/bin
CLI_NAMES := ccmd classic-commander

## help: Display this help message
help:
	@echo "Usage: make [target]   (release: make release <x.y.z>)"
	@echo ""
	@echo "Targets:"
	@awk '/^##/ { printf "  \033[36m%-20s\033[0m %s\n", substr($$2, 1, length($$2)-1), substr($$0, index($$0, $$3)) }' $(MAKEFILE_LIST)

## build: Compile application bundle (.app), incrementing BUILD_NUMBER
build:
	@./scripts/build.sh

## debug: Fast single-architecture debug build (-Onone)
debug:
	@DEBUG=1 ./scripts/build.sh

## run: Kill running app, rebuild (fast debug), and launch application
run: kill debug
	@echo "==> Launching $(APP_NAME).app..."
	@open "$(APP_BUNDLE)"

## kill: Terminate running application instances
kill:
	@echo "==> Terminating running $(APP_NAME) instances..."
	@pkill -x "$(APP_NAME)" 2>/dev/null || true
	@sleep 0.2

## test: Run native Swift unit test suite
test:
	@./scripts/test_cli.sh
	@./scripts/test.sh

## install-cli: Link the ccmd / classic-commander commands into BIN_DIR (default /usr/local/bin; APP=path to the .app)
install-cli:
	@test -x "$(APP)/Contents/Resources/bin/ccmd" || { echo "Error: $(APP) has no Contents/Resources/bin/ccmd (build or install the app, or pass APP=...)" >&2; exit 1; }
	@mkdir -p "$(BIN_DIR)"
	@for n in $(CLI_NAMES); do ln -sfn "$(APP)/Contents/Resources/bin/ccmd" "$(BIN_DIR)/$$n" && echo "==> $(BIN_DIR)/$$n -> $(APP)/Contents/Resources/bin/ccmd"; done

## uninstall-cli: Remove the ccmd / classic-commander links from BIN_DIR
uninstall-cli:
	@for n in $(CLI_NAMES); do if [ -L "$(BIN_DIR)/$$n" ]; then rm "$(BIN_DIR)/$$n" && echo "==> removed $(BIN_DIR)/$$n"; fi; done

## docs-screenshots: Render the design-system screenshots in docs/images/design-system (offscreen)
docs-screenshots:
	@./scripts/doc_screenshots.sh

## coverage: Run the tests with code coverage; fails unless every function and closure is called
coverage:
	@./scripts/coverage.sh --check

## dmg: Build styled DMG distribution package
dmg:
	@./scripts/build_dmg.sh

# Capture positional arguments for release targets (e.g. make release 1.1.0)
ifeq ($(firstword $(MAKECMDGOALS)),release)
  RELEASE_TARGET_VERSION := $(word 2,$(MAKECMDGOALS))
  ifneq ($(RELEASE_TARGET_VERSION),)
    $(eval $(RELEASE_TARGET_VERSION):;@:)
  endif
endif

# Only accept VERSION from the make command line, never from the environment.
RELEASE_VERSION := $(or $(RELEASE_TARGET_VERSION),$(if $(filter command line,$(origin VERSION)),$(VERSION)))

## release: Release a new, higher version (make release <x.y.z>), build DMG, tag & publish
release:
	@if [ -z "$(RELEASE_VERSION)" ]; then \
		echo "Error: A version is required: make release <x.y.z> (current: $$(cat VERSION))" >&2; \
		exit 1; \
	fi
	@./scripts/release.sh "$(RELEASE_VERSION)"

## revoke: Reset permissions and clear macOS caches
revoke:
	@echo "==> Revoking macOS permissions for $(BUNDLE_ID) and resetting caches..."
	@tccutil reset All "$(BUNDLE_ID)" 2>/dev/null || true
	@touch "$(APP_BUNDLE)" 2>/dev/null || true
	@/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R "$(APP_BUNDLE)" 2>/dev/null || true
	@qlmanage -r 2>/dev/null || true
	@qlmanage -r cache 2>/dev/null || true
	@killall Dock 2>/dev/null || true
	@echo "✅ Revoke and cache reset complete."

## clean: Remove build artifacts and temporary files
clean:
	@echo "==> Cleaning build artifacts..."
	@rm -rf build .build /tmp/RunSwiftTests*
	@echo "✅ Clean complete."

BIN_NAME := sic
INSTALL_DIR := /usr/local/bin
BUILD_DIR := .build/release

.PHONY: install uninstall build clean

install: build
	sudo install -d $(INSTALL_DIR)
	sudo install -m 755 $(BUILD_DIR)/SoundIntercepter $(INSTALL_DIR)/$(BIN_NAME)
	@echo "installed → $(INSTALL_DIR)/$(BIN_NAME)"

uninstall:
	sudo rm -f $(INSTALL_DIR)/$(BIN_NAME)
	@echo "removed $(INSTALL_DIR)/$(BIN_NAME)"

build:
	swift build -c release

clean:
	swift package clean

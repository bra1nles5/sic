INSTALL_DIR := /usr/local/bin

.PHONY: all sic postproc setup transcribe clean

all: sic postproc setup transcribe

sic:
	$(MAKE) -C sic install

postproc:
	@command -v ffmpeg >/dev/null || { echo "error: ffmpeg not found (brew install ffmpeg)"; exit 1; }
	@echo "postproc: ffmpeg OK"

setup:
	transcribe/setup.sh

transcribe:
	sudo install -m 755 transcribe/pipeline $(INSTALL_DIR)/transcribe
	sudo install -m 755 transcribe/summarize $(INSTALL_DIR)/summarize
	sudo install -m 644 transcribe/sic_filters.py $(INSTALL_DIR)/sic_filters.py

clean:
	$(MAKE) -C sic clean

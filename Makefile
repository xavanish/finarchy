CARGO ?= cargo
PLUGIN_DIR ?= $(if $(XDG_CONFIG_HOME),$(XDG_CONFIG_HOME),$(HOME)/.config)/omarchy/plugins

.DEFAULT_GOAL := check
.PHONY: check build install link unlink test advanced

advanced:
	mkdir -p target/mpv
	"$$(qmake6 -query QT_INSTALL_LIBEXECS)/moc" $$(pkg-config --cflags-only-I Qt6Quick) native/video.cpp -o target/mpv/video.moc
	$(CXX) -std=c++20 -O2 -fPIC -shared -Itarget/mpv native/video.cpp -o target/mpv/libfinarchyvideo.so $$(pkg-config --cflags --libs Qt6Quick Qt6OpenGL mpv)
	install -m755 target/mpv/libfinarchyvideo.so ui/mpv/libfinarchyvideo.so.new
	mv -f ui/mpv/libfinarchyvideo.so.new ui/mpv/libfinarchyvideo.so

# Setup checks do not install packages, touch profiles or restart the desktop shell.
check:
	CARGO="$(CARGO)" scripts/finarchy-setup check

build:
	CARGO="$(CARGO)" scripts/finarchy-setup build

install:
	CARGO="$(CARGO)" scripts/finarchy-setup install

link:
	PLUGIN_DIR="$(PLUGIN_DIR)" scripts/finarchy-setup link

unlink:
	PLUGIN_DIR="$(PLUGIN_DIR)" scripts/finarchy-setup unlink

# Isolated checks only: never install the binary or query a real saved session.
test: build
	"$(CARGO)" test --locked
	FINARCHY_TEST_BIN="$(CURDIR)/target/release/finarchy" python3 tests/protocol.py
	FINARCHY_TEST_BIN="$(CURDIR)/target/release/finarchy" python3 tests/discovery.py
	python3 tests/setup.py
	python3 tests/metadata.py
	python3 tests/test_seerr.py
	python3 tests/lab/test-resumed-identity.py

CARGO ?= cargo
PLUGIN_DIR ?= $(if $(XDG_CONFIG_HOME),$(XDG_CONFIG_HOME),$(HOME)/.config)/omarchy/plugins

.PHONY: check build install link unlink test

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
	python3 tests/lab/test-resumed-identity.py

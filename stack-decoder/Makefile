# stack-decoder Makefile
#
# Builds a single static binary for the current platform by default. Cross-
# compile targets are provided for macOS (x64/arm64), Linux (x64/arm64), and
# Windows (x64). No external libraries are required — everything is in src/.
#
# Usage:
#   make                # native build -> bin/stack-decoder
#   make mac-arm64      # macOS Apple Silicon
#   make mac-x64        # macOS Intel
#   make linux-x64      # Linux x86-64
#   make linux-arm64    # Linux ARM64 (Raspberry Pi 4/5 64-bit, etc.)
#   make win-x64        # Windows x64 (produces .exe; needs x86_64-w64-mingw32-g++)
#   make clean
#   make test           # round-trip verify against bundled test stacks

CXX       ?= c++
CXXFLAGS  ?= -std=c++17 -O2 -Wall -Wextra -Wno-unused-parameter
SRCDIR    := src
BIN       := bin/stack-decoder
SRCS      := $(SRCDIR)/main.cpp $(SRCDIR)/decoder.cpp $(SRCDIR)/encoder.cpp

# Detect native OS/arch for the default target
UNAME_S := $(shell uname -s 2>/dev/null)
UNAME_M := $(shell uname -m 2>/dev/null)

.PHONY: all clean test mac-arm64 mac-x64 linux-x64 linux-arm64 win-x64

all: $(BIN)

$(BIN): $(SRCS) $(SRCDIR)/bytes.h $(SRCDIR)/json.h $(SRCDIR)/format.h $(SRCDIR)/decoder.h $(SRCDIR)/encoder.h
	@mkdir -p bin
	$(CXX) $(CXXFLAGS) $(SRCS) -o $(BIN)

# --- Cross-compile targets ---
# Each uses a -prefix if set, otherwise falls back to the native compiler.
# Set the cross-compiler via env, e.g.:
#   make linux-arm64 CXX=aarch64-linux-gnu-g++
#   make win-x64 CXX=x86_64-w64-mingw32-g++

mac-arm64:
	@mkdir -p bin
	$(CXX) $(CXXFLAGS) -arch arm64 $(SRCS) -o bin/stack-decoder-mac-arm64

mac-x64:
	@mkdir -p bin
	$(CXX) $(CXXFLAGS) -arch x86_64 $(SRCS) -o bin/stack-decoder-mac-x64

# Universal macOS binary (requires both -arch builds supported by one clang)
mac-universal:
	@mkdir -p bin
	$(CXX) $(CXXFLAGS) -arch arm64 -arch x86_64 $(SRCS) -o bin/stack-decoder-mac-universal

linux-x64:
	@mkdir -p bin
	$(CXX) $(CXXFLAGS) $(SRCS) -o bin/stack-decoder-linux-x64

linux-arm64:
	@mkdir -p bin
	$(CXX) $(CXXFLAGS) $(SRCS) -o bin/stack-decoder-linux-arm64

win-x64:
	@mkdir -p bin
	$(CXX) $(CXXFLAGS) $(SRCS) -o bin/stack-decoder-win-x64.exe -static

# --- Test: round-trip verify against sample v7000 stacks (if present) ---
TEST_STACKS := ../revtestexternal/revExternalTest.livecode \
               ../revtestexternal/revtestexternal.livecode \
               ../engine/src/Environment.rev

test: $(BIN)
	@for f in $(TEST_STACKS); do \
		if [ -f "$$f" ]; then \
			echo "=== verify $$f ==="; \
			./$(BIN) verify "$$f" || exit 1; \
		fi; \
	done
	@echo "All available tests passed."

clean:
	rm -rf bin

# Makefile for dream_rangefinder

.PHONY: build test format check all clean

# Build the project
build:
	gleam build

# Run tests
test:
	gleam test

# Format code
format:
	gleam format src test

# Check formatting without modifying
check:
	gleam format --check src test

# Run everything: format check, build, test
all: check build test

# Clean build artifacts
clean:
	rm -rf build/


# Contributing to swift-mcp-toolkit

Thanks for your interest in contributing!

## Development setup

- Requires Swift 6.2.3+ (Xcode 26.2+ on Apple platforms), matching the MCP Swift SDK 1.0 toolchain floor
- Format code with `make format` and ensure lint passes with `make lint`
- Run tests with `swift test`

## Pull requests

- Create a feature branch from `main`
- Add tests for changes
- Keep commits focused and messages clear
- Ensure CI passes on Linux, macOS, and iOS

## Code style

- Uses `swift-format` with `.swift-format` in this repo
- Prefer small, composable APIs and clear naming

## Reporting issues

- Include steps to reproduce
- Include Swift and OS versions

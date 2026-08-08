# Contributing to extendo

Thank you for your interest in contributing to extendo! This document provides guidelines and information for contributors.

## Getting Started

1. Fork the repository
2. Clone your fork locally
3. Set up your development environment (see [DEVELOPMENT.md](DEVELOPMENT.md))
4. Create a branch for your changes

## Reporting Bugs

Before creating a bug report, please check existing issues to avoid duplicates.

When reporting a bug, include:
- macOS version
- extendo version
- Steps to reproduce
- Expected behavior
- Actual behavior
- Any relevant Console.app logs

Use the [bug report template](.github/ISSUE_TEMPLATE/bug_report.md) when creating issues.

## Requesting Features

Feature requests are welcome! Please use the [feature request template](.github/ISSUE_TEMPLATE/feature_request.md) and include:
- Clear description of the feature
- Use case / why this would be useful
- Any implementation ideas (optional)

## Pull Requests

### Before Submitting

1. Ensure your code builds without errors
2. Run the test suite: `xcodebuild test -scheme extendoTests -destination 'platform=macOS'`
3. Test your changes manually
4. Update documentation if needed

### PR Guidelines

- Keep changes focused - one feature or fix per PR
- Write clear commit messages
- Update CHANGELOG.md for user-facing changes
- Follow the existing code style

### Code Style

- Use Swift's standard naming conventions
- Keep functions focused and reasonably sized
- Add comments for non-obvious logic
- Avoid force unwrapping where possible

Consider using SwiftLint for consistent code style (optional but recommended).

## Development Workflow

1. Create a feature branch from `main`
2. Make your changes
3. Test thoroughly
4. Submit a pull request
5. Address any review feedback

## Architecture Overview

- **AppDelegate.swift** - App lifecycle, menu bar setup, permission handling
- **ClipboardManager.swift** - Clipboard monitoring and history management
- **HotkeyManager.swift** - Global keyboard shortcut registration
- **SettingsManager.swift** - User preferences and shortcut configuration
- **LocalizationManager.swift** - Localized string handling

## Testing

The project includes unit tests in the `extendoTests` target. When adding new functionality, please include appropriate tests.

## Questions?

If you have questions about contributing, feel free to open an issue for discussion.

## License

By contributing to extendo, you agree that your contributions will be licensed under the MIT License.

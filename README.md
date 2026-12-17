# Homelab (iOS)

Personal SwiftUI client for a self-hosted dashboard backend. Configuration is injected at build time via secrets.

- iOS 26+, SwiftUI, no third-party packages. The Xcode project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`.
- Build configuration lives in `Config/Private.xcconfig` (not in git); see `Config/Private.example.xcconfig`.
- Demo fixtures and all CI artifacts are encrypted; see `scripts/crypt.sh`.
- Architecture notes (Dutch): `ARCHITECTURE.md`.

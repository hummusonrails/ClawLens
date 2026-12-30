# Contributing to ClawLens

Welcome. You can help even if you have never opened Xcode or worn a pair of G2 glasses.

## Pick a starting point

- **Five minutes** · Follow the [getting started guide](Docs/Getting-started.md) and identify a step that was unclear.
- **On iPhone** · Try an original paragraph in a language you read. Check line breaks, text size, display contrast or VoiceOver navigation.
- **On macOS** · Run the [offline checks](#local-checks). A short, generated case for a real document or pagination problem is useful.
- **On Linux** · Run the Go checks and look at the [bridge protocol](Bridge/README.md).

Search the issues for related work first. Small fixes can go straight to a pull request. For new network destinations, permissions, dependencies or changes to how personal data is handled, open an issue to discuss the user benefit and privacy tradeoffs before writing a large patch. Read the [Code of Conduct](CODE_OF_CONDUCT.md).

**Please protect your data.** Use invented text and the built-in samples. Remove personal names, file paths, hostnames, private messages, device details and credentials from reports. Avoid attaching raw logs, books, archives, signing files or screenshots of your own library. [Report security problems privately](SECURITY.md).

## Local checks

For a hands-on walkthrough, pick a [manual test](Docs/Testing.md) that fits your device. You can check reading, search, accessibility and exports without an agent or glasses.

Open the project from a checkout. The reading and app targets use Xcode 26 or later on macOS. Install an iOS 26 or later simulator runtime and an iPhone simulator in Xcode for the test runner. Full checks also use Python 3, Make and Go 1.24 or later with a C compiler for the race detector.

| Command | Scope |
| --- | --- |
| `make docs` | Guide links and image descriptions, offline with Python 3 |
| `make reader` | Unicode, cards, generated EPUBs, workspace edits, shared selections, destinations and requests |
| `make ios` | Debug build for iPhone Simulator |
| `make simulator` | Local storage, Keychain, protected UI and end-to-end assistant, sharing and reader flows on a disposable simulator |
| `make bridge` | Go tests with the race detector and `go vet` |
| `make check` | All of the above, in order |
| `make interop` | Optional integration test of the Swift client and Go bridge over HTTPS |

If you use an alternate Xcode installation, set `DEVELOPER_DIR` to its Developer directory. On a physical iPhone, set a unique bundle identifier and your own signing team in an untracked `Local.xcconfig` at the repository root. Omit those settings from the pull request. Simulator builds need no development team.

Use **⌘U** in Xcode on an empty simulator to debug an individual test. The command-line simulator runner creates a separate device and removes only the device it created. Checks use synthetic content and a local test server. Never connect the test suite to a live agent.

For changes to the wire protocol, run `make interop` on macOS. It builds a throwaway copy of both components and exercises them together with an in-memory test agent on loopback. It adds a short-lived test certificate only to a new simulator and deletes that simulator afterward. The host, your iPhone and existing simulators keep their trust settings. This check covers the phone and glasses roles, page turns, resuming, clearing, redirect handling and response size limits. It does not pair with physical glasses.

## Send a change

1. Fork the repository and create a focused branch from `main`.
2. Follow the surrounding Swift style or run `gofmt` on changed Go files. Keep source files under the appropriate [project directory](Docs/Architecture.md).
3. Exercise the changed behavior. For a bug, give a short reproduction and add a focused regression check when it protects a real boundary. For UI changes, try compact and large iPhones, larger text and both appearances.
4. Review `git diff --check` and `git diff --cached` before committing. With [Gitleaks](https://github.com/gitleaks/gitleaks) installed, check your tree with `gitleaks dir --redact .` from a clean checkout.
5. Open a pull request describing what people can now do, how you verified it and what remains untested. Distinguish simulator results from physical device results.

Maintainers review the change, run the relevant checks and may suggest a smaller first step. A docs-only update can describe the steps you verified.

## Contribution terms

ClawLens is source-available for **noncommercial use only**. Read the [ClawLens Noncommercial License 1.1](LICENSE) before contributing. You keep your copyright. By submitting a contribution you agree to make it available under that same license. Only submit work you have the right to share, and identify any third-party material and its terms.

The official App Store download is separately licensed. A repository contribution does not automatically grant separate App Store distribution rights. Maintainers must obtain any additional permission needed from the contributor before including that contribution in the official app.

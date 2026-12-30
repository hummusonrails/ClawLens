<p align="center">
  <a href="Docs/Gallery.md"><img src="Docs/Images/panorama.png" width="100%" alt="Sunset in the lenses of a pair of glasses above a mountain lake, with the OpenClaw mascot in orbit"></a>
</p>

<h1 align="center">ClawLens</h1>

<p align="center"><strong>OpenClaw on Even Realities G2</strong><br>Build a board on iPhone. Take it to G2.</p>

<p align="center"><strong><a href="https://apps.apple.com/us/app/clawlens-for-g2/id6852341595">Download on the App Store</a></strong></p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Noncommercial%20only-116551?style=flat-square" alt="Strictly noncommercial source license"></a>
  <img src="https://img.shields.io/badge/Swift-5-BC4323?style=flat-square" alt="Swift 5 language mode">
  <img src="https://img.shields.io/badge/iOS-17%2B-243A5B?style=flat-square" alt="Requires iOS 17 or later">
  <img src="https://img.shields.io/badge/Go-1.24%2B-126682?style=flat-square" alt="Optional bridge requires Go 1.24 or later">
  <a href="CONTRIBUTING.md"><img src="https://img.shields.io/badge/PRs-welcome-116551?style=flat-square" alt="Pull requests welcome"></a>
</p>

<p align="center">
  <a href="Docs/Gallery.md">Gallery</a> ·
  <a href="Docs/Getting-started.md">Guide</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="Bridge/README.md">Bridge</a>
</p>

<p align="center">
  <a href="Docs/Images/home.png"><img src="Docs/Images/home.png" width="18%" alt="My day on iPhone, with Day brief pinned above the tool grid"></a>
  <a href="Docs/Images/g2-home.png"><img src="Docs/Images/g2-home.png" width="78%" alt="Day brief in the G2 simulator showing time left before a review and what to do next"></a>
</p>

<p align="center"><sub>Day brief on iPhone and in the Even Hub simulator. The surroundings are illustrative.</sub></p>

## What You Can Do

- **Ask OpenClaw** for a brief, a meeting recap or the latest mail from a source you connect. Review the request and destination before sending.
- **Get a second opinion** from [Dot, Duet, Muse or your own assistant](Docs/Second-agent.md). Choose the question and any context to share.
- **Give a talk** with timed cues in your field of view. A separate audience display shows slide titles and keeps your notes private.
- **Focus, study or read** offline. Start a timer, flip a flashcard or [add a DRM-free EPUB from Files](Docs/Getting-started.md#add-an-ebook). Choose a chapter and resume where you left off. Text files, page scans and text-based PDFs work too.
- **Make it yours** in Studio. Start with a blank board or one of eight presets. Duplicate any of the 36 tools to change its name, icon, prompt, timing or cards.

<p align="center">
  <a href="Docs/Images/studio.png"><img src="Docs/Images/studio.png" width="31%" alt="Studio showing four boards and their tools"></a>
  <a href="Docs/Images/ask.png"><img src="Docs/Images/ask.png" width="31%" alt="Ask showing a sample answer about a design review"></a>
  <a href="Docs/Images/second.png"><img src="Docs/Images/second.png" width="31%" alt="Second opinion with a choice of assistants"></a>
</p>

<p align="center"><a href="Docs/Gallery.md">See seven views through G2 →</a></p>

## Quick Start

[Download ClawLens for G2 on the App Store](https://apps.apple.com/us/app/clawlens-for-g2/id6852341595) for iPhone (iOS 17 or later). You can try the local tools offline; see [Connect Your Glasses](#connect-your-glasses) to set up G2 and live assistant features.

### Build from source

From a checkout on a Mac with Xcode 26 or later and an iPhone simulator, run the following command.

```sh
open ClawLens.xcodeproj
```

Select **ClawLens**, choose an iPhone simulator and press **⌘R**. The SwiftUI app has no external packages. Try a rehearsal without an account, glasses or a server.

1. In **Studio → New board**, choose **On stage**.
2. Open **Quick pitch**. Press play, rehearse the first cue and move to the next.
3. Choose **View on G2** to explore ways to share your cues.

For an offline answer, try **Ask → See example answer**. For an original short reading, open **Tools → Books → The blue hour**.

## Connect Your Glasses

Pair G2 in the Even app. Each connection is optional. ClawLens uses the routes below and leaves Bluetooth pairing to Even.

| What you want | How to get there |
| --- | --- |
| ClawLens in the G2 menu, with voice, mail, news and books | [Run one setup command](Glasses/README.md) on the computer with OpenClaw |
| A single card or a script | [Mirror a notification or import text into Even Teleprompt](Docs/Getting-started.md#take-a-card-to-g2) |
| Live answers on iPhone | [Connect your OpenClaw gateway or private bridge](Docs/Getting-started.md#connect-an-assistant) over HTTPS |
| Voice on G2 | [Configure an Even AI Custom agent](Bridge/README.md#3-connect-the-phone-and-glasses) |
| A board you can swipe through | [Run the bridge and use Even Hub developer preview](Bridge/README.md#interactive-board). Try the private display in a browser first. |

Your agent determines which data and actions are available. Give it only the permissions it needs. The [optional Go bridge](Bridge/README.md) keeps the gateway credential on your server. Read [where data goes](Docs/Privacy.md) before connecting.

## Contributing

Start with [one manual check](Docs/Testing.md) on a screen size or accessibility setting you use. [Report a bug](SUPPORT.md) with fictional examples, or read the [contribution guide](CONTRIBUTING.md) before opening a pull request. Please follow our [code of conduct](CODE_OF_CONDUCT.md) and [report security issues privately](SECURITY.md).

<details>
<summary><strong>Project layout and checks</strong></summary>

[Architecture](Docs/Architecture.md) explains how these pieces work together.

| Directory | Contents |
| --- | --- |
| `ClawLens/` | SwiftUI app, App Intents and local storage |
| `Glasses/` | App for the G2 menu, its OpenClaw plugin and the setup command |
| `Bridge/` | Go server, browser display and Even Hub integration |
| `Docs/` | User guides, screenshots and developer notes |
| `Tests/` | iPhone app and UI tests |
| `Tools/` | Import, simulator, interoperability and artwork tools |

```sh
make docs     # Check local links and image descriptions with Python 3
make bridge   # Run Go tests with the race detector, then vet
make check    # Run all standard checks on macOS with Xcode, Python 3 and Go 1.24+
make interop  # Exercise the app and bridge together
```

</details>

## License

**Noncommercial use only.** The [ClawLens Noncommercial License 1.1](LICENSE) covers this source, forks and builds made from it. You may study, modify and share it under the same terms. Internal business use, consulting, resale and commercial services are prohibited.

The official App Store download has separate terms. ClawLens is an independent project by Yalla DevRel LLC. OpenClaw and Even Realities retain their own names and marks. See the [artwork notices](Docs/Artwork.md) and [release notes](CHANGELOG.md).

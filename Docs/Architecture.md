# A map of ClawLens

The app and the bridge can be built independently. The iPhone app has no embedded web view, direct Bluetooth transport or shared database with Even. The bridge is optional and has no dependency on the iOS build.

## Boards and local state

[ClawLensApp](../ClawLens/ClawLensApp.swift) presents Lens, Tools, Ask, Studio and Glasses. [ToolCatalog](../ClawLens/ToolCatalog.swift) defines the starting tools. [Workspace](../ClawLens/Workspace.swift) holds editable tools and boards. A board refers to tools by ID. Two boards can share an editor and data. A duplicate has a distinct identity.

[LibraryStore](../ClawLens/LibraryStore.swift) applies edits to a copy, validates it and writes the workspace atomically before exposing it to the UI. The shelf and workspace use separate protected files excluded from backup. Keep a reply paired with its originating thread in memory. Changing the connection, assistant or request invalidates that context. A late result must never replace an answer on a different route.

[ToolDetail](../ClawLens/ToolDetail.swift) chooses a tool experience. Local tools include a [notebook](../ClawLens/Notebook.swift) and [rehearsal](../ClawLens/Stage.swift). [Dictation](../ClawLens/Dictation.swift) requires on-device speech recognition. [Requests](../ClawLens/Requests.swift) asks the user to review a destination before sending a live request.

## A shared board is a selection

[BoardPayload](../ClawLens/BoardPayload.swift) turns selected material into bounded cards. [ShareBoard](../ClawLens/ShareBoard.swift) previews them. [BoardSession](../ClawLens/BoardSession.swift) and [BoardRemote](../ClawLens/BoardRemote.swift) synchronize a live session with the [server](../Bridge/board.go). A display never receives a phone credential. A stale control cannot overwrite a newer revision.

The [display routes](../Bridge/displays.go) distinguish a private remote from the title-only audience view. The server filters the response before it reaches the audience. [Device controls](../Bridge/web/device.js) use the optional local SDK. The browser works without the SDK.

## ClawLens in the G2 menu

The [glasses app](../Glasses/README.md) is separate from the iPhone app and the bridge. Its [web files](../Glasses/web/app.js) run inside Even. [hub.js](../Glasses/web/hub.js) is the only module that calls Even, and [stage.js](../Glasses/web/stage.js) keeps a stack of screens. Books are laid out on the phone and stay there.

The [plugin](../Glasses/plugin/index.js) adds one path to the OpenClaw gateway and accepts one [linked pair of glasses](../Glasses/plugin/link.js). An answer waits on the computer, so a locked phone can return for it. [setup.mjs](../Glasses/setup.mjs) installs the plugin, builds the app with one allowed address and adds it to the owner's Even account.

## The path from a page to a card

1. [Bookshelf](../ClawLens/Bookshelf.swift) takes input from the system pickers or editor. [PageShortcut](../ClawLens/PageShortcut.swift) accepts one image from Shortcuts. An incoming page waits for review if another reading is open.
2. [Importing](../ClawLens/Importing.swift) converts the selection locally. Vision processes photos in selection order. [DraftEditor](../ClawLens/DraftEditor.swift) keeps each image’s text editable and asks before dropping any blank pages. PDFKit extracts selectable text. [EPUB](../ClawLens/EPUB.swift) reads bounded archive entries in memory, checks their integrity and follows the package spine without executing content. It skips protected font resources and refuses protected text. Metadata, headings and section starts are mapped to cards using UTF-8 offsets.
3. [Reading](../ClawLens/Reading.swift) keeps the full text separate from the short cards. Glances favor word boundaries, preserve grapheme clusters and cap bytes as well as character counts. Teleprompt scripts preserve the text and split at UTF-8 boundaries below Even's file size limit.
4. [Reader](../ClawLens/Reader.swift) controls pace and navigation. [FindPlace](../ClawLens/FindPlace.swift) creates an in-memory search index that distinguishes lines broken within a word from actual spaces. [LibraryStore](../ClawLens/LibraryStore.swift) bookmarks added EPUBs and saves other readings only when requested. Reimporting identical book text keeps the existing bookmark. [PrivacyCurtain](../ClawLens/PrivacyCurtain.swift) covers the window, including sheets, when inactive.
5. [HandOff](../ClawLens/HandOff.swift) offers separate actions for Teleprompt files, a notification, voice reading and an interactive board. A book can export all numbered files in one operation. A board selection is linked in memory to the book ID and first card. Only the matching live selection can return a position. Reading locally never starts a network request.

## Questions and voice commands

[Ask](../ClawLens/Ask.swift) keeps one in-memory exchange. [Gateway](../ClawLens/Gateway.swift) validates a chosen HTTPS address, stores a saved connection in Keychain and uses an ephemeral URL session. It rejects redirects, limits response sizes and never automatically retries an uncertain action. [Preferences](../ClawLens/Preferences.swift) resets a draft credential when the destination changes.

[Companion](../ClawLens/Companion.swift) defines assistant profiles. [AssistantReview](../ClawLens/AssistantReview.swift) separates a local handoff from a live request. [CompanionPanel](../ClawLens/CompanionPanel.swift) works with a named route or another agent. The [bridge adapter](../Bridge/advisors.go) resolves a named route to a server-approved destination. Each receipt identifies one exchange. An [Even AI session](../Bridge/voice.go) can use only routes enabled for voice.

The [bridge](../Bridge/server.go) accepts a separate credential for each client. It rebuilds the allowed request and chooses the upstream agent from the server's private configuration. The [voice reader](../Bridge/reader.go) handles glasses commands before any forwarding. While a reading is active, even an unknown command stays local to the bridge. Requests from the phone can still ask questions. A new reading replaces the previous one. Each expiry timer belongs to just one reading.

## Where to start a change

| Area | Source | Verification |
| --- | --- | --- |
| Boards, second assistants and sharing | `ClawLens/Workspace.swift`, `Companion.swift`, `BoardPayload.swift` | `make reader`, `make simulator`, `make interop` |
| Import, card sizes and session URLs | `ClawLens/EPUB.swift`, `Reading.swift`, `Gateway.swift` | `make reader` |
| Local storage and permissions | `ClawLens/LibraryStore.swift`, `PrivacyInfo.xcprivacy` | `Tests/App` and a passcode-enabled device for lock behavior |
| App navigation and accessibility | `ClawLens/Design.swift`, `ClawLensApp.swift`, individual screens | `Tests/UI`, compact and large iPhones, VoiceOver |
| Optional server | `Bridge/` | `make bridge` with generated credentials and a loopback test gateway |
| Client and bridge together | `Tools/Interop/` | `make interop` on a Mac with Xcode and Go |

See [the contribution guide](../CONTRIBUTING.md) for setup. Keep test fixtures invented and disposable. A passing simulator check covers the phone interface only. Real notification mirroring, Teleprompt controls, voice recognition and locked-device protection need physical hardware.

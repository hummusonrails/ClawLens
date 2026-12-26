<p align="center"><a href="../README.md"><img src="../.github/banner.svg" width="100%" alt="ClawLens. OpenClaw on your G2."></a></p>

# ClawLens Bridge

The bridge and any version you build from this source are for [noncommercial use only](../LICENSE). Use a personal instance for a personal project. Internal business deployments, paid hosting and client services are prohibited.

Connect one iPhone and its glasses to your own OpenClaw installation. The bridge keeps the gateway credential on the computer. Use it to ask your agent through Even AI, reach a second assistant, control a selection of cards or read by voice.

The phone’s local tools, reader, Teleprompt exports and notifications work independently. For questions from the phone alone, you can connect directly to a trusted [OpenClaw Chat Completions endpoint](https://docs.openclaw.ai/gateway/openai-http-api) over HTTPS. A gateway owner token may grant full control. Prefer a dedicated bridge token.

## Before you start

- Run OpenClaw on a computer you control. Use an isolated instance with a dedicated agent, no personal workspace and only the tools it needs. Start with tools disabled. A prompt can trigger an action if the agent has permission.
- Enable `gateway.http.endpoints.chatCompletions.enabled` and keep the authenticated gateway bound to loopback. Use the [OpenClaw guide](https://docs.openclaw.ai/gateway/openai-http-api) for the configuration that applies to your installation. The gateway and bridge run on the same host.
- Plan a **private HTTPS address** reachable from the iPhone. Use a trusted TLS certificate and a reverse proxy restricted to your private network. Keep the gateway and bridge ports off the public internet. Check that the proxy does not log request bodies or authorization headers.
- Build with Go 1.24 or later on macOS or Linux. There are no third-party Go packages.

## 1. Build and create private settings

From the repository root, start with a new settings file outside the checkout. The commands below keep the generated tokens out of your terminal history.

```sh
umask 077
mkdir -p "$HOME/.config/clawlens" "$HOME/.local/bin"
go -C Bridge build -trimpath -o "$HOME/.local/bin/clawlens-bridge" ./cmd/clawlens-bridge
"$HOME/.local/bin/clawlens-bridge" init "$HOME/.config/clawlens/private.json"
```

Open the file with a local editor. Do not paste it into a chat, cloud document, issue or command line. Keep its permissions at `0600`.

| Field | Set it to |
| --- | --- |
| `Gateway` | The loopback origin of your local OpenClaw gateway, such as `http://127.0.0.1:18789`. Only the port can change. |
| `Agent` | Your dedicated agent ID, such as `companion`. Configure this agent in OpenClaw first. |
| `GatewayToken` | The dedicated gateway's strong bearer credential. Keep it on this host. |
| `PhoneToken` | The generated value for ClawLens on your iPhone. |
| `GlassesToken` | The other generated value for the Even app. |

All three tokens must be different, each with 32 to 256 printable ASCII characters and no spaces. The bridge generates the two client tokens independently. It refuses to overwrite an existing file.

## 2. Start the bridge

```sh
"$HOME/.local/bin/clawlens-bridge" serve "$HOME/.config/clawlens/private.json"
```

The listener is `127.0.0.1:8787`. Configure the private reverse proxy to forward the routes below to this listener. Preserve the method, body, content type and Authorization header. Forward `If-Match` for board controls. Disable caching and buffering of sensitive data. If using a prefix, strip it at the proxy. Do not use redirects. Allow only your own devices to reach it.

A request for `/v1/models` without a token should return HTTP 401 at the bridge. No endpoint needs a token in the URL. If you need to rotate credentials, stop the service, replace the affected values securely and restart it. A restart clears the reading, boards, display codes and assistant replies, and starts a new glasses conversation. Existing OpenClaw history remains subject to the host's retention settings.

## 3. Connect the phone and glasses

1. In ClawLens, go to **Ask → Connect OpenClaw**. Enter the private HTTPS base address and **PhoneToken**. Leave **Agent ID** blank. Verify the destination, choose **Check connection** and then **Save connection**.
2. Send a harmless question. A connection check validates the models list. The first question also tests the upstream agent.
3. Under **Glasses → Voice control**, check and copy the chat URL. In Even, open **Even AI → Settings → Agent configuration → Custom agent**. Enter a name, the complete URL ending in `/v1/chat/completions` and **GlassesToken**. Save and select it. Never enter the gateway owner token in Even.
4. Ask a short question through the glasses. The bridge chooses the configured agent and keeps a separate conversation for the glasses. Check the [Even setup guide](https://support.evenrealities.com/hc/en-us/articles/18505639031055-Custom-Agent-Setup-Guide) if your version has different menus.

## Interactive board

You can try a private display in a web browser without glasses. The Even Hub preview adds controls on G2. It requires access to Even Hub developer mode and compatible firmware. The iPhone app never impersonates the Even app or opens a direct Bluetooth session.

1. **Optionally add Even Hub.** From the source root, run `make sdk` before the Go build. It verifies SHA-512 digests for the Even Hub SDK 0.0.16 and @evenrealities/pretext 0.1.4 (MIT), then copies just the two modules and the included license into the ignored web directory. The latter module measures line breaks locally against the G2 font. No text goes to a font service. Review the licenses before distributing a build. Rebuild and restart. No SDK is required for Even AI, phone controls or browser use.
2. **Choose the cards.** In ClawLens open **Glasses → Interactive board**. Select the tools, individual notes, replies or reading you want. Check the preview. Enable only the additional screens you need. Starting sends the selection to the bridge.
3. **Try a browser.** Open the private URL ending in `/lens/` on a trusted device. Enter the one-time code shown on the phone. Use the buttons to move, select a tool and return to the menu. Keep the page open.
4. **Use G2.** Follow the [Even Hub quickstart](https://hub.evenrealities.com/docs/get-started/quickstart) and enable Developer Mode in Even. On your computer, use the official CLI with `evenhub qr --url https://your-server.example/lens/`, replacing the example with the exact private display URL, including any prefix and the trailing slash. Scan from Even. Enter a fresh private display code. Swipe to move, tap to select or act, double tap to return to tools. Double tap from the menu to leave.
5. **End the session** from ClawLens when you finish. Closing the page alone leaves the board running.

One display of each type can be paired. Each pairing code expires after five minutes or five failed tries. Requesting a new one disconnects the previous display of that type. The entire board expires after one hour. A paired private display can read and control the selected cards, including checkmarks and timers. These changes stay in the live board. Reopen the source tool to update your saved data.

For **slides**, enable the audience screen when starting the board. Open the audience URL ending in `/slides/` on a trusted screen. Enter only its audience code. The audience sees the current slide title. It cannot change slides or see the private cue. Check titles before sharing. Keep both URLs private and leave tokens and pairing codes out of them.

For **voice**, enable voice controls in the preview. Say **“open board”** in Even AI. Try **“tools”**, **“next tool”**, **“open”**, **“tap”**, **“next”**, **“previous”** or **“repeat”**. Use **“check”** for steps, **“flip”** for flashcards and **“start”** or **“pause”** for a timer. Say **“leave board”** to return to chat. This leaves the board available to its other displays.

## Second assistants

A [second assistant](../Docs/Second-agent.md) can be another OpenClaw agent or a conversation reachable through an adapter you already operate. Configure a separate agent in OpenClaw first. Add this field to the private JSON object and restart the bridge. Replace `reviewer` with the second agent’s ID.

```json
"Advisors": [
  { "ID": "review", "Agent": "reviewer", "Voice": false }
]
```

In ClawLens choose **Second opinion → Custom**, enter a name, then **ClawLens bridge → Find available routes**. Choose `review`. Check the destination with a harmless question. To make the route available to anyone with the glasses token, set `Voice` to `true` on the server, restart and say **“ask review”**. Review the dictation before **“send question”**. Use **“last reply from review”** for the answer.

The server accepts at most 12 unique IDs. Start with a lowercase letter, use lowercase letters, digits, underscores or hyphens and stay within 32 characters. Pick short, distinct words that voice recognition can spell. Reusing a name in another profile shares the same server conversation. Keep the ID separate from the account name or address.

### Existing conversation adapter

A named adapter is an alternative to `Agent`. Use only if you already have an authorized channel to the intended conversation. A product name alone supplies no account access. Configure a private Unix socket and the two fixed operation names implemented by your adapter.

```json
{
  "ID": "desk",
  "Socket": "/run/clawlens/assistant.sock",
  "Submit": "ask",
  "Read": "status",
  "Voice": false
}
```

The bridge opens a local connection for one request, writes a single line of JSON and reads one JSON response until the adapter closes the connection. Read the entire request through the newline before replying. Closing a socket with unread bytes can reset the connection on Linux. The examples below use illustrative thread IDs.

| Step | Request | Response |
| --- | --- | --- |
| Ask | `{"tool":"ask","args":{"action":"ask","question":"Suggest a title"}}` | `{"result":{"state":"asked","thread":"first"}}` |
| Check | `{"tool":"status","args":{"action":"status","thread":"first"}}` | `{"result":{"state":"answered","thread":"first","answer":"Morning light","earlier":[]}}` |
| Follow up | `{"tool":"ask","args":{"action":"ask","question":"Try one more","thread":"first"}}` | `{"result":{"state":"asked","thread":"first"}}` |

- While waiting, return `state` of `waiting` with the same thread. A paused adapter can reject a submission with `{"result":{"state":"paused"}}`.
- Assign a fresh, private thread for a new question. Reuse it only for follow-ups. Include one entry in `earlier` for each previous completed turn. Empty objects suffice. Avoid sending full history. The bridge checks this count and thread to prevent stale replies.
- Limit replies to 64,000 UTF-8 bytes and the entire response to 512 KiB. Acknowledge submission within 55 seconds and answer status checks within 10 seconds.
- Restrict socket permissions to the service account. The adapter must enforce its own authorization, consent and recipient checks. Do not accept arbitrary tools, addresses, commands or filesystem paths from clients. Do not log questions, answers or secrets.

A route holds its most recent exchange in memory for 24 hours or until cleared, replaced or restarted. Clearing cannot cancel work already sent. Avoid repeating a timed-out request until you have checked the recipient.

## Read by voice

Open a sample in ClawLens. Under **Use on G2 → Voice reading**, review the card range and server, then start and confirm. This replaces the last selection with up to 500 cards beginning at your current position. Anyone with the glasses token can request those cards. Each spoken command and returned card passes through Even.

| Say | Result |
| --- | --- |
| “Read page” or “Repeat page” | Read the current card |
| “Next page” | Move forward unless already at the last card |
| “Previous page” | Move back unless already at the first card |
| “End reading” | Clear the selection and return to asking questions |

While reading, other glasses prompts return help. The phone can keep sending questions independently.

To pick up on your phone, tap **Resume on iPhone** in the same reading before the bridge is cleared. ClawLens checks the card number against a random selection ID held only in memory. There is no automatic sync. A different selection, an expired session or a restarted app cannot move your place. You can advance to the next card on the phone and start a new section.

Use **End and clear on bridge** in the reader or Settings to finish from your phone. A selection expires one hour after it starts, even if you keep reading.

## Protocol and troubleshooting

| Route | Authorized client | Behavior |
| --- | --- | --- |
| `GET /v1/models` | Both | Model list. Phone credentials also return the supported ClawLens features. |
| `POST /v1/chat/completions` | Both | One user message, up to 8,000 UTF-8 bytes. Non-streaming. Phone requests include a random conversation identifier. |
| `GET /v1/advisors` | Phone | Route IDs, type and voice availability. |
| `POST /v1/advisors/ask`, `/reply`, `/clear` | Phone | Send, check or clear a route. A new turn or clear must match the last known receipt. |
| `PUT /v1/board` | Phone | Start one board with up to 20 items and 500 cards total, at most 512 KiB. |
| `GET` or `DELETE /v1/board` | Phone | Read the live state or end the matching selection. |
| `POST /v1/board/control` or `/relink` | Phone | Apply an action to the selected revision or issue a new display code. |
| `/lens/` and `/slides/` | Web display | Static page, one-time code exchange and scoped state. Only the private display can send controls. |
| `PUT /v1/reading` | Phone | Replace the current reading with 1–500 nonempty cards. Maximum body 512 KiB. |
| `GET /v1/reading` | Phone | Read the selection ID, page count and zero-based index without text. |
| `DELETE /v1/reading` | Phone | Clear the active voice reading. |

Use a single `Authorization: Bearer` header for the device APIs. For older Even clients only, the glasses credential may also arrive alone in `Access-Token` or as a bearer on the chat aliases `/`, `/v1`, `/v1/` and `/chat/completions`. The bridge rejects query parameters and does not forward client routing headers, tool definitions or session overrides. It never follows gateway redirects.

- **Connection refused** · Check power, private networking, certificate trust, URL prefix and proxy configuration.
- **Models work, chat fails** · Check the OpenClaw endpoint, gateway token, selected agent and model configuration.
- **Voice goes to the wrong tool** · Exit your current mode with **“leave agent”**, **“end reading”** or **“leave board”**, then start the next one.
- **Board changed** · A second controller may have moved. Refresh before trying again. A stale request must not advance a second card.
- **Agent busy** · Wait for the current upstream chat reply. For a pending secondary question, check the last reply.

Run `make bridge` from the source root to run the Go tests and vet. They use loopback fixtures and random credentials. See [testing](../Docs/Testing.md) for end-to-end checks and [security](../SECURITY.md) for private reporting.

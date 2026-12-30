# ClawLens in the G2 menu

Open ClawLens from the menu on your glasses and use it without touching your phone. It connects to your own OpenClaw. You build it once from this folder, and nobody else runs a server for it.

| On G2 | What it does |
| --- | --- |
| **Ask** | Speak to OpenClaw or pick a saved question. Tap again to follow up. |
| **Today** and **Mail** | OpenClaw's short answer for the day. The last one opens at once. Tap to refresh. |
| **News** | Headlines and summaries from your feeds |
| **Books** | Your EPUBs, with chapters, automatic page turns and your place kept |
| **Lists** | Checklists and cue cards |
| **Timer** | Keeps going while you use the rest |

Books, Lists and Timer work without a connection.

## Before you start

- OpenClaw runs on a Mac, on Linux or in WSL, and answers you there.
- G2 is paired in the Even app on your phone.
- [Tailscale](https://tailscale.com/download) is on that computer and your phone, signed in to the same account, with [HTTPS certificates](https://login.tailscale.com/admin/dns) on.

## Set it up

Clone this repository on the computer that runs OpenClaw. From its top folder, run:

```sh
node Glasses/setup.mjs
```

It says what it will do and asks before it changes anything. Then it checks each part, asks you to sign in to Even and waits for your glasses.

1. Accept the invitation Even emails you.
2. In the Even app, open **Me → Beta tester** and install ClawLens.
3. Open ClawLens from the menu on G2. Compare its six characters with the ones on your computer and press Enter.

If it stops, fix what it names and run it again. It picks up where it left off.

To add books, lists and saved questions, open ClawLens in the Even app on your phone.

## Send a book from your computer

```sh
node Glasses/setup.mjs book ~/Downloads/book.epub
```

Then open **Books** on G2. ClawLens gets the book once and opens it. Add `--page 120` to start there, or send a book again with a page to move your place.

## Change what it does

Set any of these on the computer, then use ClawLens as usual.

```sh
openclaw config set plugins.entries.clawlens.config.agent "my-agent"
openclaw config set plugins.entries.clawlens.config.today "List today's meetings and the one task that matters most."
openclaw config set plugins.entries.clawlens.config.mail "Which unread emails need a reply today?"
openclaw config set plugins.entries.clawlens.config.feeds '["https://example.org/feed.xml"]' --strict-json
```

Today and Mail use whatever calendar, mail and task access your agent already has. To change the app itself, edit the files in `web` and run setup again.

## Update, check or remove

```sh
git pull && node Glasses/setup.mjs
node Glasses/setup.mjs status
node Glasses/setup.mjs remove
```

After an update, install the new version from **Me → Beta tester**. Remove deletes the app from your Even account, the plugin from OpenClaw and the shared path from Tailscale.

## What goes where

- Setup shares one path, `/clawlens-g2`, with devices on your Tailscale network. It leaves your other shared paths alone and stops if Tailscale Funnel would make that path public.
- Even receives the app and the address of your computer. It doesn't receive a key to OpenClaw.
- The glasses make their own key. OpenClaw answers only after you approve the matching characters on your computer, and one pair is linked at a time.
- Linked glasses can ask your agent for anything it can do. Pick a more limited agent with the `agent` setting. To unlink, open ClawLens in the Even app.
- The microphone is on only after you choose **Speak**. The speech service set up in OpenClaw turns the recording into text. Setup tests it and picks another one you already use if the first fails.
- Books and lists stay on your phone. The last book you send from the computer also stays in OpenClaw's folder there, until you send another, unlink or remove ClawLens.

## Without Tailscale

Use any private HTTPS address your phone trusts. Send its `/clawlens-g2` path to the same path on your OpenClaw gateway, then run:

```sh
node Glasses/setup.mjs --url https://claw.example.com
```

## If something isn't right

| You see | Try |
| --- | --- |
| Can't reach your computer | Wake the computer. Check that Tailscale is on there and on your phone. |
| The microphone didn't start | Allow the microphone for ClawLens in the Even app. |
| Six characters again | Run setup again and approve them. This happens after reinstalling the app. |
| No working speech service | Add one in [OpenClaw](https://docs.openclaw.ai/nodes/audio), then run setup again. |

ClawLens is for [noncommercial use only](../LICENSE). It is an independent project and is not affiliated with Even Realities.

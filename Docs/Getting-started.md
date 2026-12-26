# Get started with ClawLens

Use an iPhone running iOS 17 or later. The local tools and fictional examples work without a sign-in, network or glasses. If you build from source, read the [noncommercial terms](../LICENSE) first.

## Try a day in ClawLens

1. **Lens** opens your current board. Tap the board name to switch. Long-press a tool to feature it, hide it on this board or customize it.
2. **Tools** lists all 36 starting tools and your own copies. Try **Focus**, check an item off a list or save an observation in **Scout**. Open **Mail → Show offline example** for an example response. The app cannot see an inbox by itself.
3. **Ask** shows a sample answer you can open in the reader. Live answers require a server you choose. **Second opinion** lets you choose another assistant and contact method.
4. **Studio** organizes boards. Create **On stage**, try a pitch and change the order of your cues. Return to **My day** when you finish.
5. **Glasses** explains each route to G2. Pair glasses in Even. For a quick first test, import a sample script in Teleprompt.

<p align="center">
  <img src="Images/home.png" width="30%" alt="My day with a featured tool">
  <img src="Images/studio.png" width="30%" alt="Choosing a board in Studio">
  <img src="Images/glasses.png" width="30%" alt="Glasses setup on iPhone">
</p>

## Make it yours

In **Studio → New board**, choose My day, Work, On stage, Offscreen, Between calls, Study, Wind down, Travel or Blank board. Use **Arrange** or **Lens → Edit** to change the name, symbol, background, layout and featured tool. Drag to reorder, tap the eye to hide or swipe to remove. Choose **Save**. Removing a tool from a board preserves its notes in Tools.

In **Tools**, open the menu beside a tool. Choose **Pin** to add it to the current board or **Customize** to edit it everywhere it appears. Choose **Duplicate** for a separate version. A copy can have a different title, color, symbol, prompt, timing or saved content. Use **New tool** to start from a template. The available controls depend on the tool.

| Try this | How to set it up |
| --- | --- |
| A focused start | Pin Focus, Checklist and Quick note. Set the timer length and add a few checklist items. |
| A talk | Customize Quick pitch, Scripts or My cues. Choose manual navigation, a time limit or a speaking pace where available. Use Slide remote for slide titles and private cues. |
| Between calls | Try Meeting prep and Last time with fictional examples. Connect only the sources your own OpenClaw agent needs for live requests. |
| Study | Add Flashcards, Language and Books. Enter practice material and flip a card before showing it on a display. |
| A regular question | Duplicate Custom request. Edit the request and follow-ups, name it and pin it to the board where you need it. |

## Connect an assistant

For live requests, open **Ask → Connect OpenClaw** and follow the [connection guide](../Bridge/README.md). Use the HTTPS address and a phone credential you control. Leave the agent field empty when using the bridge. Check the destination carefully. ClawLens cannot grant access to calendar, mail, devices or other sources. You configure those permissions on your server.

Dictation needs microphone and speech permissions and a supported on-device language. You can always type instead. Review the text and recipient. A request may cause a real action if your agent has permission. Check what happened before repeating a request that timed out.

For another perspective, open **Ask → Second opinion**. Use the [assistant guides](Second-agent.md) to choose a handoff or a live route. A name such as Dot is a label for a connection you configure. You choose whether to include an earlier reply.

## Pair a live board

Open **Glasses → Interactive board**. Select a few tools and inspect the actual cards before starting. Enable only the displays you need. Use the private display code for your own screen. Use a separate audience code for a projector. Check that slide titles are safe to show. Always end the session when you finish.

The [bridge guide](../Bridge/README.md#interactive-board) covers the browser, optional Even Hub developer preview for G2 gestures and Even AI voice controls. [See the G2 gallery](Gallery.md) for seven examples. A live board is a snapshot. Changes on the live display do not overwrite your saved tools.

## Books and page scans

In **Tools → Books**, open **The blue hour** or **How to find north** to try the controls. Both are original samples.

### Bring a page

| Under Books | Choose | What happens |
| --- | --- | --- |
| **Photos** | Up to 24 clear page images in order | Apple Vision recognizes the text on iPhone. Check names, punctuation and reading order before continuing. |
| **Files** | UTF-8 text, a text-based PDF or a DRM-free EPUB with XHTML chapters | Text is extracted locally. The reading order comes from the document. Formatting and illustrations are omitted. |
| **Write** | Your own notes or text you can reuse | Give the reading a title and type or paste the passage. |

For a batch of photos, use the arrows in **Review scan** to check each page. Tap the text to correct a line, then tap **Done**. An unreadable image keeps its place as a blank page. Fill in the missing text or confirm which pages to skip when you tap **Open reader**.

ClawLens works with material you can legitimately copy. An ebook purchased in another app may be available only within that app. Look for an authorized file download from the store or publisher. ClawLens cannot sign in to a bookstore, read another app's private library or unlock protected files.

For one visible page, you can also make an Apple shortcut with **Take Screenshot** followed by **Scan a Page in ClawLens**. Set **Page** to the screenshot. In iPhone Settings, choose **Accessibility → Touch → Back Tap** to give the shortcut a gesture. Hide other information on screen first. Some apps restrict capture. Scan only material you have permission to use.

A reading holds up to 3 MB of text. Choose a shorter section if a file is large. PDFs need a selectable text layer and copying must be allowed. For a scan, use **Photos** with a clear image of the page instead. The EPUB importer rejects encrypted archives, unsupported layouts and unusually large chapters. A book with obfuscated fonts may also declare encryption and be refused.

### Read on iPhone

- Swipe horizontally or use the previous and next buttons. Tap the card number or the magnifying glass at larger text sizes to find your place. Jump by number or type a few words from the passage. Search works offline, even when a phrase spans several cards. Choose a result to open its first card.
- Tap the type control to change size or the delay. Play advances every 4 to 60 seconds while the app is active.
- Use the bookmark to keep a reading. Close it to remember your place. Remove the bookmark or long-press a saved row to remove it.
- Tap **Use on G2** for the options below. Pair the glasses in the Even app first.

## Take a card to G2

### Read a chapter

Choose **Save text to Files**. If you are partway through a reading, turn on **Start at card** to leave out the earlier text. A long reading is split into numbered parts to fit Even's script limit. In **Even → Teleprompt**, add a script, import the saved text file and start in **Manual** mode. Swipe the glasses temple or your ring to move through it. For automatic scrolling use **Auto** in Even. Save and import the next part when needed.

[Even Teleprompt guide](https://support.evenrealities.com/hc/en-us/articles/14273863878415-Teleprompt)

### Send a single card

In **Glasses → Quick glances**, send the harmless test alert and allow notifications. Switch away from ClawLens. Enable notification access and **ClawLens** in Even's glasses notification settings. If the app is missing from the list, receive its first test alert and check again. Confirm the result with another test before sending text.

From a reading, tap **Use on G2 → Send as notification**. After confirmation ClawLens schedules one alert eight seconds later. It replaces any pending ClawLens alert. Focus, notification previews and mirroring settings can prevent delivery. Text may appear on your lock screen or other devices.

[Even notification guide](https://support.evenrealities.com/hc/en-us/articles/14274501482639-Notifications)

### Ask a question or read by voice

Follow the [bridge guide](../Bridge/README.md) to connect an agent. The phone can ask questions with a compatible gateway alone. Voice reading uses the optional bridge and a separately configured Even AI Custom agent. Choose how many cards to send. Review the range and destination before starting.

To continue on your phone, return to **Use on G2 → Voice reading** in the same reading and tap **Resume on iPhone** before ending the session. A bookmark keeps that place after you close the reader. Ending the session, changing servers or quitting ClawLens breaks the link to the voice position. You can clear the bridge from **Settings** even after reopening the app.

## Clean up

End active boards and readings and clear any bridge replies first. **Settings → Erase local data** clears boards, notes, tools, bookmarked readings, connection, preferences and local alerts on this phone. Remove copies you made elsewhere separately. See [Privacy](Privacy.md) for details.

Use your glasses only when it is safe to read. Keep your attention on your surroundings. For help, use [support](https://yalladevrel.com/clawlens.html).

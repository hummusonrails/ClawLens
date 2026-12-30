# Testing ClawLens

Choose a path that matches what you have. The [build and test commands](../CONTRIBUTING.md#local-checks) cover the phone and bridge independently. Use a spare test installation with invented text. Never erase a library you want to keep.

## Boards and assistants

1. Create a blank board and pin Focus from Tools. Switch to another board, come back and check the pin survived. Duplicate Focus, change the copy's duration and confirm the original is unchanged. Hide the copy and find it in Tools.
2. Put two invented items on a checklist. Check one, close the app and reopen it. Verify your choice survived. Delete the board and confirm the checklist remains available in Tools.
3. Open **Ask → Second opinion**. Choose a handoff, then cancel before copying or sending anything. Confirm a name alone never sent a question. Try a second profile on a duplicate and check that replies stay separate.
4. Open **Glasses → Interactive board** with sample content. Check that audience and voice access start off. Review the selection and verify an unselected note stays out of the preview. Cancel.
5. On a disposable private bridge, pair the private and audience views separately. Confirm private cue text never reaches the audience. Try an expired code, relink and verify the old screen loses access. End the board.

## Reader and export

1. Open **Tools → Books → The blue hour**. Move forward a card, close the reader and reopen it. The unsaved sample starts at the beginning.
2. Tap the card number or search button. Search for **bicycle**, select the result and verify you land on card 4. Choose **Use on G2**. With **Start at card 4** enabled, the exported file should start with the current card.
3. Save a bookmark, move to another card, close the reader and open the saved entry. Confirm it resumes at your last position. Remove this test entry with the bookmark.
4. Try **Ask → See example answer → Open in reader** with no network connection. The example can be read and exported without configuring a server.
5. Open **Which ebooks work? → Add EPUB from Files**. Cancel once, then choose a DRM-free EPUB with several chapters. Check the title and author, find a numbered chapter, move one card, close and relaunch. Add the same file again and verify there is one entry at your saved place. A protected book should leave the shelf unchanged.
6. From a later chapter in a long test book, open **Use on G2**. Check **Start at my place**, save all parts to an empty folder and inspect the numbered text files. The first should start at your card. No text should be lost or repeated at the joins.
7. On a disposable paired bridge, preview the rest of a short chapter. Swipe, play and pause on the interactive board. Resume at this card on the phone and reopen the book. Check the position, then confirm a different book or a replaced board cannot claim that position.

## Accessibility and input

- Use a compact iPhone in both appearances. Increase the text size under **Settings → Accessibility → Display & Text Size → Larger Text**. Check Lens, Tools, Ask, Studio and Glasses, then open Books.  Confirm that the import options stack, that you can scroll to the end of a long card and that you can close the reader.
- With VoiceOver, navigate a sample without swiping on the card. Locate the search, speed, bookmark, playback and glasses controls. Check the card number and use the previous and next actions. Record any unclear ordering or missing labels.
- In **Write**, paste a short paragraph, a right-to-left sentence and an emoji with a skin-tone modifier. Check the keyboard, the **Done** button, line wrapping and the exported UTF-8 text.
- Select three new page images in order, with a blank one in the middle. Check that the third page stays third. Fill in the middle page or explicitly confirm skipping it. Delete any test copies when finished.

## Checks that need physical devices

| Equipment | What to check |
| --- | --- |
| Passcode-enabled iPhone | Use invented text. Switch apps with the editor, reader or a sheet open. Confirm that the app switcher conceals the content. Verify locked-device file and Keychain protection in a local test build. |
| iPhone and paired G2 | Import a sample in Even Teleprompt and try manual page turns. Enable mirroring and send the test notification from **Glasses → Quick glances**. Record whether it reached the phone and the glasses separately. |
| Private bridge and G2 developer preview | Pair one harmless board. Try a tap, scroll, double tap and the phone remote. Verify that the private display stops after the board ends. |
| Supported speech language | Start and stop a short dictation. Edit the result and cancel. Decline microphone permission and verify typed requests still work. |
| Private bridge and a test agent | Use separate phone and glasses credentials. Start a short voice reading, advance with “next page”, resume on iPhone and clear the selection. Verify that the test agent received no reading text. |

A report is useful even if only one of these paths is available. Say which steps you tried and whether you used a simulator or hardware. Please follow the [reporting guide](../SUPPORT.md) before sharing any results.

# Data flow and deletion

There is no ClawLens account, advertising SDK, developer analytics service or publisher-operated content server. Reading works offline. The optional bridge is designed to run under your control. Whoever operates a server can inspect data sent to it. Only connect to one you trust.

| Action | Data and destination | How to clear it |
| --- | --- | --- |
| Edit boards and tools | Layouts, prompts, local notes, timers, checklists, practice content and assistant settings such as names, addresses and route IDs stay in a protected folder on iPhone, excluded from backup. | Edit or clear the content, or use **Erase local data**. Removing a board or unpinning a tool retains the tool's data. |
| Dictate a question or note | The microphone is active during dictation. Speech recognition must be available on the device. ClawLens uses the editable transcript and does not save an audio file. | Cancel before saving or sending. Remove any note you chose to keep. |
| Open an image, file or typed passage | The iPhone reads the selection. A chosen photo or file provider may first retrieve it from cloud storage. Recognition runs on the phone. | Close the unsaved reading. Your originals remain in the source app. |
| Bookmark | Title, text, reading position and source are written to a protected, backup-excluded folder. | Remove the bookmark or erase local data. |
| Change reading settings | Card time and type size are saved with the tool on this phone. | Erase local data. |
| Check and save a server | The check sends a bearer token to the chosen HTTPS models endpoint. Save stores the connection in the device-only Keychain, accessible while unlocked. | Forget the server and revoke its token with the issuer. Keychain entries can survive uninstalling an app. |
| Send a question | The server receives the prompt, agent selection and a random conversation identifier. It may retain text, invoke tools and contact providers. The app never attaches your shelf. | New chat changes the conversation ID. Delete server history directly with its operator. |
| Ask another assistant | The copy option writes a local clipboard item. A Mail draft includes the chosen address and reviewed text. A direct live request goes to your server. A bridge route can pass the question to an external conversation. Only include text you intend to send. | Clear the clipboard, draft, conversation or remote history where applicable. A bridge route retains its latest exchange in memory for up to 24 hours. Clear the bridge reply before disconnecting. This cannot recall a sent message. |
| List bridge routes or check for a reply | The phone contacts the configured bridge with its phone token. A route ID and receipt identify an exchange. Replies stay in memory on iPhone unless you choose to save a copy. | Clear the remote route. Changing connections clears in-memory threads. Remove any saved copies separately. |
| Start an interactive board | The chosen tools and cards go to the bridge. A paired private screen can see and control them. An optional audience screen gets the current slide title. Enabled voice controls make responses available to the glasses. | End the board on the phone. It expires after one hour. Closing a browser alone leaves it active. A new pairing code invalidates the previous display of that type. |
| Start voice reading | Up to 500 cards starting at the current card go to your bridge. It holds one selection in memory for up to an hour. Even receives each card it requests. | Choose **End and clear on bridge**, say “end reading” or stop the bridge. Check any logs, backups and Even history separately. |
| Resume on iPhone | The phone asks for a random selection ID, card number and count. ClawLens matches the selection in memory before moving your place. | Clear the bridge to remove its position. Remove a local bookmark to forget a saved place. |
| Copy a card or server URL | The iPhone clipboard receives it with a 10-minute expiration and local-only flag. | Copy something else. Other apps may have read it already. |
| Export a script | Files receives a separate copy. You choose whether to import it into Even, which may back up scripts. | Delete the file, any cloud copies and the Even script. |
| Send an alert | One local notification may appear on the lock screen, glasses or other devices. | Clear notifications in ClawLens and on any receiving devices. |

Before you erase the phone or change connections, end the live board, clear any active voice reading and clear second-assistant replies on the bridge. **Settings → Erase local data** clears the workspace, shelf, connection and local alerts on this phone. Other apps and services, including Mail, Even, your server and model providers, have their own storage and deletion controls. You can manage app permissions in iPhone Settings.

The app covers its interface when a scene becomes inactive. This does not prevent screenshots or hide alerts. Hide unrelated text before using a screenshot shortcut. Don't include personal material in support requests. [Report security concerns privately](../SECURITY.md).

[Published privacy policy](https://yalladevrel.com/clawlens-privacy.html)

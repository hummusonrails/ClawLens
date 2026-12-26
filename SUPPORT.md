# Getting help

Start with the [illustrated guide](https://yalladevrel.com/clawlens.html) or the [offline instructions](Docs/Getting-started.md). If you are unsure where a problem starts, try **Tools → Focus** or **Tools → Books → The blue hour**. That sample works without a server, an account or glasses.

## Common questions

| What happened | Try this |
| --- | --- |
| A tool is missing | Search **Tools**. Use its menu to pin it to the active board. In **Lens → Edit**, check the eye icon and tool order. |
| An edit affected another board | Boards can share a tool. Use **Tools → Duplicate** for an independent version, then pin the copy. |
| Mail, meetings or a device returns only an example | Live data requires a [server](Bridge/README.md) that can reach that source. Check the agent's permissions. |
| A second assistant has no response | Check the [contact method](Docs/Second-agent.md). A copy action places text on the clipboard. A draft waits for you to send it in Mail. For a live route, verify the route name and check the last reply before retrying. |
| The display won't connect | Use an unexpired code for the correct display. Requesting a new code disconnects the old display of that type. Check [board setup](Bridge/README.md#interactive-board). |
| The page is in another reading app | Look for an authorized EPUB, text file or PDF download. If the app permits copying the page, you can use **Write** or scan an image you have permission to use. ClawLens cannot open another app’s private downloads. |
| A scan missed a page | Select the photos in reading order. In **Review scan**, move between pages with the arrows. Paste in missing text, or try a sharper image with larger type and a single column. |
| A PDF opens without readable text | Some PDFs contain only images. Use a text-based copy that allows copying, or scan permitted page images with **Photos**. |
| The reading disappeared | Only bookmarked readings stay on the shelf. A bookmark saves the text and remembers your position when you close the reader. |
| The script is on my phone but I can’t see it on G2 | Open Teleprompt in Even, import the text file from Files and start it. If there are several parts, import them in order. |
| A notification reached only my phone | Follow **Glasses → Quick glances**. After the first test alert, enable ClawLens in Even and check iPhone notification permissions and Focus settings. |
| The server test failed | Check the private HTTPS address, the certificate and network access on the phone. For the bridge use the phone token. For live requests check the [server requirements](Bridge/README.md). |
| My voice question gets a reading prompt | While a reading is active, the bridge handles glasses commands locally. Say “end reading” to finish it before asking a question. |

## Contact the project

- For private setup help, email [hello@yalladevrel.com](mailto:hello@yalladevrel.com?subject=ClawLens%20support).
- For a reproducible bug or feature request, search the repository’s **Issues** tab. Choose **New issue** if you cannot find a match. Include your app version, the steps and what you expected to see. The forms are public.
- For a vulnerability, use the [private reporting process](SECURITY.md). For a community concern, follow the [code of conduct](CODE_OF_CONDUCT.md).

Keep credentials, addresses, device identifiers, reading material, screenshots of your library and unedited logs out of reports. Use an original example or one of the built-in readings instead.

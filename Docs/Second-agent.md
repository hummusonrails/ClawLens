# Ask a second assistant

Your primary OpenClaw conversation stays separate. Send a draft to another assistant when you want a second opinion. You choose the text, the recipient and how to get a reply.

## Add one or several

1. Open **Ask → Second opinion**. You can also find the tool in **Tools**.
2. Choose a provider or **Custom**. Set the display name and choose **Contact using**.
3. Follow the setup instructions for that assistant. Check the destination and save. For example, the Dot profile gives you **Ask Dot**.
4. To keep another assistant alongside it, duplicate the tool in **Tools** and set up the new copy. The copy starts without a recipient. Pin the tools you use most.
5. Use **Change** to update a connection or remove an assistant.

A display name helps you recognize a destination. It cannot sign you into an account, select a model or verify who runs a server. Never enter a provider password, session cookie or API key in a profile. Availability depends on your account, region and plan.

## Pick the handoff that fits

| Contact using | Where the question goes | Where to find the answer |
| --- | --- | --- |
| Copy for another app | Copy the reviewed text, paste it into the intended conversation and send it there. | Read it there or paste a reply in ClawLens. |
| Draft in Mail | Open a draft with one address. Verify the sender, recipient and question, then send in Mail. | Check the assistant or mail account. You can paste the answer back. |
| ClawLens bridge | Choose an existing route on your own [bridge](../Bridge/README.md#second-assistants). Review the destination and question before sending. | Open the tool and check the last reply. Voice is available only if the owner enabled it for this route. |
| OpenClaw agent | On a direct server connection, enter the ID of a different [OpenClaw agent](https://docs.openclaw.ai/cli/agents) you have configured. | Read the reply in the tool and choose whether to continue the conversation. |

Use the bridge option when your server is the ClawLens bridge. It fixes the primary agent on the server. The direct option needs an OpenClaw endpoint that authorizes the second agent. A Claude model running under OpenClaw, for instance, has a different conversation from your personal assistant account.

## Where to set up an account

| Assistant | Start here |
| --- | --- |
| [Dot](https://learn.chatgpt.com/docs/dots/channels) | Open your dot in ChatGPT or its connected Slack conversation. For email, open the dot’s desktop profile and connect Email in contact info. Copy the assigned address under `dotmail.com`, including any workspace subdomain. Send from the account the dot recognizes. |
| [Claude Duet](https://support.claude.com/en/articles/17631495-get-started-with-claude-duet) | Open Duet on your phone or the web. Choose your main conversation or the intended channel. Paste there and check the response. Channels can share memory. |
| [Muse](https://www.meta.com/help/superintelligence/1149305437517250/) | Open Muse in the app or WhatsApp. If using email, ask Muse to set up an address, verify your sending account and copy the assigned `muse.ai` address. Confirm any requested actions in Muse. |
| [Gemini](https://support.google.com/gemini/answer/19051148?hl=en) | Sign in to an eligible account. Open the agent chat if available. Review connected services and permissions before you paste a question or approve a task. |
| [Copilot](https://support.microsoft.com/en-us/microsoft-365-copilot/using-copilot-tasks) | Open your Copilot conversation. Paste the question there. Use Tasks for longer work when available and follow progress in Copilot. |
| [Grok Bot](https://docs.grok.com/grok-bot/computer-and-apps) | Choose a Bot and check who can access it. For email, check Connect apps for its `mail.grokbot.com` address and configure how it handles incoming mail. Receiving mail alone may not start a task. |

Choose **Custom** for another assistant. For unsupported mail formats, use the assistant’s own app. ClawLens does not read your inbox or scrape conversations. A personal assistant that only offers a chat interface needs the manual handoff unless you already have an authorized adapter.

## Get a reply on G2

With an answer on the phone, tap **View on G2** and choose how to share the cards. To use voice directly, set up [Even AI](../Bridge/README.md#3-connect-the-phone-and-glasses) and connect a voice-enabled route.

1. Choose **ClawLens bridge → Find available routes** and check the route with the bridge owner. Save it. Use its exact short ID in voice commands, even if you have renamed the tool.
2. For a route called `dot`, say **“ask dot”** on its own. Wait for the prompt and dictate your question.
3. Review all the cards with **“next”** and **“previous”**. Say **“send question”** on the last card or **“cancel”** to discard.
4. Say **“last reply from dot”** to check the answer. Use **“next”**, **“follow up”** or **“leave agent”**. You can also check the reply in ClawLens.

On the phone, **Add last primary reply** adds the answer to your editable draft. Sending it is a separate decision. Bridge questions are limited to 1,400 Unicode code points. A new question replaces the last exchange on that route. A follow-up reuses the conversation. Profiles pointing at the same route share that route’s last exchange.

## Privacy and recovery

- Anyone with a glasses token can access voice-enabled routes. Even handles spoken requests and returned text. Start with voice off.
- Your server and recipient can retain messages, consult tools or act. Treat an assistant’s reply as untrusted text. Verify a consequential answer before acting on it.
- The bridge keeps one current exchange per route in memory for up to 24 hours. Use **Clear bridge reply** to forget it sooner. Clearing a reply or changing a profile cannot recall a delivered message or clear the recipient’s history.
- If delivery is uncertain, check the recipient before retrying. A dropped connection does not cancel remote work. If you change a server, verify the route again.
- Review [data handling](Privacy.md) before sharing private material.

# Security policy

Please report a suspected vulnerability privately. Examples include a token sent to the wrong server, document parsing that reaches the network, or a reading accessible to the wrong client.

## Report a problem

Open the repository's **Security** tab and choose **Report a vulnerability**, or email [hello@yalladevrel.com](mailto:hello@yalladevrel.com?subject=ClawLens%20security) with the subject **ClawLens security**. Avoid public issues, discussions and pull requests until a fix is available.

Include the affected component and version, expected and actual behavior, likely impact and a minimal reproduction with invented data. Redact tokens, private addresses, names and file paths. Never send a real book, private log, Apple signing file or live server configuration. We will confirm the issue, coordinate a fix with the reporter and publish remediation guidance when appropriate. The current stable release and the default branch receive security fixes.

## Protect your setup

- Limit the bridge to a private network with HTTPS. Give it a separate, restricted OpenClaw instance. A gateway owner token may grant broad control.
- Keep the private configuration outside this repository. Use a different token for the phone and for Even. Protect both as access to the agent.
- A token copied into a public issue or commit should be considered exposed. Revoke or rotate it immediately on its issuing server. Deleting a message or a local Keychain entry cannot revoke it.
- Only enable an assistant for voice if it may be reachable from the glasses. Anyone who holds a valid client credential may be able to use the corresponding server capabilities. Check each destination before enabling it.
- Keep display pairing codes private. Use only an audience code on a projector. End boards when finished and rotate client credentials if you lose a device.
- [Review the data flows](Docs/Privacy.md), including where notifications, scripts and voice readings can remain after local deletion.

Use only systems you control and synthetic inputs to demonstrate a problem. Please avoid disrupting live services or accessing anyone else's data.

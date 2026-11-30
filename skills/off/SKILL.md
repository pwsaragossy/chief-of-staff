---
name: off
description: Switch the chief-of-staff off for this conversation only, for simple work its gates would slow down. Only the owner runs it, by typing /chief-of-staff:off.
disable-model-invocation: true
---

# Off for this conversation

The plugin's hook already handled this message. Answer in one line, in the owner's language:

- If this turn's context holds the line "chief-of-staff: OFF for this conversation", say the plugin is off in this
  conversation only (no specialists, reviewer, track or screen gate), and that /chief-of-staff:on brings it back.
- If it does not, say the switch did not take: this folder is outside a chief-of-staff project (the plugin is already
  silent here), or the message did not start with /chief-of-staff:off.

Then carry on with whatever the owner asked in the same message.

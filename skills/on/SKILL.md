---
name: on
description: Switch the chief-of-staff back on in this conversation after /chief-of-staff:off. Only the owner runs it, by typing /chief-of-staff:on.
disable-model-invocation: true
---

# On again

The plugin's hook already handled this message. Answer in one line, in the owner's language: the plugin is on again
in this conversation, and its gates count from this message. If this turn's context does not hold the line
"chief-of-staff: ON again for this conversation", say the switch did not take (the message must start with
/chief-of-staff:on, inside a chief-of-staff project folder).

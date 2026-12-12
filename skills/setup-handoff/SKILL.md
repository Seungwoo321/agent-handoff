---
name: setup-handoff
description: Configure Agent Handoff against a user-selected dedicated Neon or PostgreSQL database using either an existing Neon connector or the local CLI.
---

Do not install or migrate automatically just because this skill loaded.

1. Ask which **dedicated** database to use. If an authorized Neon connector
   exists, reuse it and show project, branch, database, and installed schema
   version before requesting setup approval. Never inspect or copy its token.
2. State which bundled migrations from `sql/` will be applied. Request one
   setup approval for those named migrations on that exact target. Apply each
   in order, preserving its transaction boundary; do not re-run or drop a live
   schema. An uninitialized target cannot admit normal handoff operations.
3. Use an existing connector with a reader role for subsequent read-only use.
   For normal CLI writes, the user may use their trusted runtime secret store
   or open the local Agent Handoff Settings dialog with
   `agent-handoff configure --gui`. The user enters credentials directly,
   never in the conversation. Explain if the runtime lacks desktop access.
4. Verify with a harmless read and distinguish a reachable empty schema from
   a missing schema or denied role. One database serves multiple project IDs;
   do not create a database per project by default.

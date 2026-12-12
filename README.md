# Agent Handoff

An MIT-licensed, model-neutral task handoff ledger for Git-based development.
One private PostgreSQL database can hold many projects. Each project has its own
task keys; each task may point to a different repository and target branch.
Codex and Claude Code use the same CLI. Neither contains your product roadmap,
full chat, source diffs, local paths, financial information, or credentials.

## Install

- CLI (Python 3.10+): `pipx install .` from a clone; add `'[desktop,claude]'` as
  a pip extra to enable local credential settings and the optional Claude reader.
  A desktop app executing a local command must be able to find its installed CLI.
- Codex Desktop/CLI: add this repository as a local marketplace source and
  install **Agent Handoff**. An extracted Codex release archive has the same
  source layout. OpenAI's documented ZIP upload is a developer submission
  path; direct personal ZIP import is not assumed.
- Claude Code: `/plugin marketplace add <path-to-clone>`, then
  `/plugin install agent-handoff@agent-handoff`. For a local session, the skills
  also work with `claude --plugin-dir <path-to-clone>`.
- Claude Desktop: in Customize → Plugins, use the custom plugin upload with the
  Claude ZIP, if enabled on your account. A chat-only runtime cannot run the
  host CLI just because the plugin is installed. Use a local Claude Code
  session for CLI operations. The optional native Claude connection setting
  feeds the bundled local MCP reader; it is not copied to the CLI.

See [OpenAI plugin packaging](https://developers.openai.com/plugins/build/plugins),
[OpenAI desktop-only submission](https://developers.openai.com/plugins/deploy/desktop-only),
[Claude plugin installation](https://support.claude.com/en/articles/13837440-use-plugins-in-claude),
and [Claude user configuration](https://code.claude.com/docs/en/plugins/manifest-reference#user-configuration).
Read [setup and verification](docs/setup.md) before applying migrations.

## Use

Run one privileged setup on a dedicated empty database, then use a limited role.
Configure the CLI locally with `agent-handoff configure --gui` (desktop extra
and Tk), `agent-handoff configure` (masked terminal prompt), or an injected
`HANDOFF_DATABASE_URL` secret. Use a limited role with TLS host verification.
`agent-handoff doctor` only prints a status, never the DSN. Do not paste the
connection string into a chat or a command line. There is no plaintext fallback.
For a headless machine inject its secret through approved runtime settings.

```sh
agent-handoff create sample fix-preview \
  --repo github.com/example/sample --target main \
  --base-sha 0123456789abcdef0123456789abcdef01234567 \
  --design-ref 'docs/design.md@v2' --goal 'Fix preview cropping' \
  --done-when 'Merge checked fix; attach native visual evidence'
agent-handoff get sample fix-preview
export HANDOFF_LEASE="$(agent-handoff keygen)"
agent-handoff claim sample fix-preview --holder session-7 --platform codex-macos
agent-handoff checkpoint sample fix-preview --epoch 1 --next-step 'Run native smoke'
agent-handoff heartbeat sample fix-preview --epoch 1
```

Use the epoch returned by claim, not a guessed value. Keep the lease private
to its session and reuse it if claim times out. Before finishing, inspect the
actual merge commit on the Git host; `finish` records supplied evidence and
does not itself contact Git. Another project can have the very same task key
and remains separate in lookup. See [the operating contract](docs/design.md).

## What this tool does not do

It does not start coding sessions, send Slack messages, poll/dispatch work on
its own, or enforce Git host permissions. The supervisor must verify the next
session accepted its assignment, and the Git host remains responsible for
actual push/merge authorization. Installer and skill are opt-in; there are no
auto-load hooks that inject task history or launch networks. Public releases
never contain your private DB information or data.

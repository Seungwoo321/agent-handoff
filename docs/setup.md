# Setup, credentials, and release verification

## One-time schema install

1. Select an existing dedicated private PostgreSQL database (Neon is optional).
   It may hold all the projects within one trusted workspace. Do not select a
   product database. For Neon, test on a disposable branch first.
2. Show the selected project, branch, database, and migration versions 001 and
   002. Apply only after approval, with the migration owner. Never create roles
   or change a production database simply because someone loaded the skill.
3. Apply the two versioned SQL files in order. Use a direct verified-TLS
   connection for schema admin. For a shell that injects an admin secret:
   `psql "${HANDOFF_ADMIN_DATABASE_URL}" -v ON_ERROR_STOP=1 -f sql/001_handoff.sql -f sql/002_read_and_roles.sql`
   Use your secret manager or psql service/password configuration if other users
   on the machine can see command arguments. These scripts are transactional
   and deliberately fail on reapplication; inspect installed versions before
   retrying after a connection failure. Do not drop objects to work around errors.
4. Have the database administrator issue distinct login roles and grant the
   appropriate group only: `agent_handoff_reader` for the native reader,
   `agent_handoff_client` for normal session operations, and
   `agent_handoff_operator` for registration, unblocking, and takeover.
   Provision credentials privately. Each database is one trust boundary;
   project keys separate lookup, **not tenant authorization**. Separate
   databases or additional authorization are required for mutually untrusted teams.
5. Configure using the local dialog or masked prompt and run `agent-handoff
   doctor`. In Claude Code, the optional native secret setting is only for
   the local reader MCP; use a reader credential there. CLI settings feed CLI
   commands, and cloud runtimes should inject secrets rather than storing them
   in project settings. On Neon, use `sslmode=verify-full`.

## Alternative: already connected Neon plugin

Use the existing connector authorization instead of exporting credentials.
Select the same project/branch/DB explicitly. For setup, run the distributed
migration statements in their original order via the plugin's transaction
action. If it wraps a transaction itself, omit the outer BEGIN/COMMIT. If it
does not support PostgreSQL roles, transactional DDL, or selecting your target,
use the direct setup route. Do not apply via a privileged connector silently.

For read-only use, invoke `handoff.read_task` using the connector's bounded
SQL and an explicit reader role if available. For example using synthetic IDs:
`SELECT handoff.read_task('get', '{"project":"sample","task":"fix-preview"}'::jsonb);`
This path does not need a second Neon sign-in. For a write, use the normal CLI
or an adapter that binds values as parameters, uses a scoped role, and keeps
the per-session lease out of visible prompts and logs. Do not copy a live lease
into SQL text from a skill. For plugins that can only execute as owner, limit
use to owner-approved setup rather than ongoing session traffic.

## Package and test

Run `python scripts/package.py` to build two release ZIPs and SHA-256 sums.
A tag-driven workflow attaches the ZIPs to a GitHub Release. The archives
include SQL migrations and the setup documents, but no connection strings.
CLI installation is a distinct step; the ZIP includes the CLI source.
Archive checks are not proof of successful desktop loading.

Required release acceptance on actual apps: install using each supported route;
verify a masked input can configure an isolated DB without credentials appearing
in chat; run a handoff from a local claim to another environment, including
a competing claim or stale writer rejection; cold reopen the app and read the
same task. Test both clients before claiming working desktop compatibility.

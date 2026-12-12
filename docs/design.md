# To-be: compact, portable work handoff

[README](../README.md) · [한국어 README](../README.ko.md) · [Database setup](setup.md)

## Architecture

![Coding agents use the shared CLI. PostgreSQL holds task state, while Git remains the source of truth for design, code, and merges.](../assets/architecture.svg)

The CLI and the optional Neon connector use the same database contract.
The connector can reuse its own existing authorization for approved schema setup and reads.
Project IDs separate tasks within one trusted workspace; a shared database is not cross-tenant authorization.

## Task lifecycle

```mermaid
stateDiagram-v2
    [*] --> Ready
    Ready --> Running: claim and issue an epoch
    Running --> Running: heartbeat or checkpoint with current lease
    Running --> Running: stale takeover issues a new epoch
    Running --> Ready: release for voluntary handoff
    Running --> Blocked: record blocker and next step
    Blocked --> Ready: supervisor unblocks
    Running --> Done: record verified merge and evidence
    Done --> [*]
```

A stale takeover requires two hours without a heartbeat, the last observed epoch, and the supervisor's notice reference.
An old lease cannot update task state after takeover. That guard does not revoke Git permissions or prove that a notification was delivered.

## Source of truth and invariants

Git hashes and target refs anchor the actual state. A design pointer identifies
the desired state. The ledger is not authoritative about source or release.
A project groups small work units by ID; a unit holds goal, acceptance, one
next action, optional retrievable checkpoint, and evidence. Several related
units can run in one session; a new PR does not mandate a new session.

- Ready → running: a claim starts an epoch with a local capability key.
  Row locking prevents concurrent claims; an identical retry observes its epoch.
- Running → running: heartbeat and bounded checkpoint accept only the current
  lease and epoch. Before Git mutation a worker rechecks ownership. There is
  still a race at Git: enforce one integration actor or repository guard when
  strict fencing across systems is necessary.
- Running → ready or blocked: release deliberately or record a concrete blocker.
  A supervisor explicitly unblocks based on the last observed epoch.
- Running → done: record the verified merge SHA and evidence URL after checking
  Git and acceptance. A duplicate for the same owner and evidence is harmless.
- Stale running → running: after two hours with no heartbeat, a supervisor
  first checks remote partial work and notifies the owner. Record the notice
  reference and compare the previous epoch. Discard the optional checkpoint
  pointer, not files; the new owner starts from a verified published base.
  Never store credentials or chat history in the ledger. Events and dispatch
  decisions are outside the module; a real orchestrator verifies receipts.

The API does not prove a notification was delivered or a remote merge occurred;
it stores the operator's receipt. Automatic Slack notifications, product
development tasks, and Git permissions are outside the release.

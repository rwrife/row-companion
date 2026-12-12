# Sync backend contract

Sync remains local-only by default. Nothing in the application constructs the
CloudKit transport or invokes delivery. A future feature must obtain explicit
opt-in, configure the private CloudKit database and entitlements, and supply a
durable outbox before enabling it.

`SyncEnvelope` version 1 serializes project, piece, named counter, note,
reference, document metadata and row-event values. It rejects unknown versions.
Document metadata does not include PDF bytes; a relative path is local to the
originating installation, not proof that a document exists on another device.
Consumers must validate decoded values and relationships before applying them.

Persist an operation before attempting delivery. A row event uses its original
event UUID as its operation UUID; retries must reuse the whole operation, not
recreate it with a new timestamp or revision. `SyncOutbox` detects conflicting
reuse while pending. CloudKit uses immutable records keyed by operation UUID
and checks existing content on a create collision. Acknowledge and persist the
outbox only after `delivered`; a crash before acknowledgement causes a safe
replay. A collision, account error, network error or retry must retain the
pending operation. The caller must serialize outbox updates and schedule retries.

`SyncHistory.compare` accepts ordered, complete event histories. It recognizes
only identical histories or exact prefix extensions; divergent, reordered,
duplicate, or changed events return both branches as a conflict. It never sums
counts, applies a branch, or resolves a conflict. Persist both branches and
require an explicit resolution before changing history. The older set-based
planner is not sufficient for accepting remote history.

## Remaining work

This is a transport and data contract, not an enabled sync feature. There is no
durable outbox integration, inbound enumeration/change tokens, deletion or
tombstone protocol, schema migration, authenticated apply transaction,
cross-device conflict-resolution workflow, PDF transfer, or automatic retry
scheduler. Inbound deduplication and conflict retention must be transactional
with local writes. Metadata revisions and causal ordering are not enforced by
the transport. CloudKit record and payload size limits still need handling.
The adapter needs signed builds, configured containers and real multi-device
testing before use. No real iCloud or device testing was performed here.

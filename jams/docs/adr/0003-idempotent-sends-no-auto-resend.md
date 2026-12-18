# ADR 0003: One key, one send; unclear results are never re-sent

**Status:** Accepted

**Context:** A timeout or HTTP 5xx from Gmail doesn't say whether the email went out. Retrying
could send it twice.

**Decision:** Each send has a deterministic idempotency key (`draft:<application>:<type>`, or
`outreach:<application>:initial|followup1`) on a log that must be Approved before the single send
call. The key is unique on the object, so the database refuses a second one. Approving re-reads the
draft `FOR UPDATE` and re-checks its status, so two tabs cannot both approve it. Unclear outcomes
become Needs Review. A person checks the Sent folder and marks it Sent or Failed. Automatic retries
cover only read-only jobs (feeds, reply check).

An Approved log that is still unsent after 15 minutes means the queued job never ran. The Ops
Center counts and lists those so they can be resolved the same way.

**Consequences:** No duplicate emails. Occasionally a person must check one email by hand.

**Note (Phase 27):** the keys used to carry `Datetime.now().getTime()`, which made every key unique
per run and so made the unique constraint useless; deduplication rested entirely on a read-then-write
check that two overlapping runs could both pass. The timestamp is gone.

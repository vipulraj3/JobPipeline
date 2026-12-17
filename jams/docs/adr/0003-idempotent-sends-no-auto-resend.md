# ADR 0003: One key, one send; unclear results are never re-sent

**Status:** Accepted

**Context:** A timeout or HTTP 5xx from Gmail doesn't say whether the email went out. Retrying
could send it twice.

**Decision:** Each send has a unique idempotency key and a log that must be Approved before the
single send call. Unclear outcomes become Needs Review. A person checks the Sent folder and marks
it Sent or Failed. Automatic retries cover only read-only jobs (feeds, reply check).

**Consequences:** No duplicate emails. Occasionally a person must check one email by hand.

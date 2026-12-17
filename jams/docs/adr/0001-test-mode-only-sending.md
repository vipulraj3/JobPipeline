# ADR 0001: Test-mode-only sending

**Status:** Accepted

**Context:** JAMS can email recruiters on your behalf. A mistake (wrong recipient, duplicate,
runaway job) would reach real people and can't be undone.

**Decision:** Every send path refuses unless test mode is on, and in test mode the recipient is
the JAMS Test Setting address or the connected mailbox. Recruiter addresses are kept
(Intended Recipient) but never used. Live sending needs a separate, reviewed code change.

**Consequences:** Safe to build, test and demo end to end. Going live is deliberately a project
of its own, not a checkbox.

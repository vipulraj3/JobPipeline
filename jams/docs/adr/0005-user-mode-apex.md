# ADR 0005: Apex runs with sharing and in user mode

**Status:** Accepted

**Context:** Apex runs in system mode by default, which can bypass permissions.

**Decision:** All classes are `with sharing`. Queries use `WITH USER_MODE` and saves use
`AccessLevel.USER_MODE`, so the JAMS_User permission set is the real gate. The only exceptions are
two trigger handlers that read parent records to fill fields.

**Consequences:** New fields must be added to JAMS_User before code can use them, and the user who
runs tests and deploys needs that permission set.

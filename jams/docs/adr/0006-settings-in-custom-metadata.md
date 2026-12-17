# ADR 0006: Switches live in custom metadata, safe by default

**Status:** Accepted

**Context:** Automation, test mode and limits must be easy to change, deployable and safe if
missing.

**Decision:** One `JAMS_Setting__mdt` record named Default, kept in the repo. `JamsSettings`
falls back to automation off and test mode on if the record is missing.

**Consequences:** Settings are versioned with the code. Changes made in Setup are overwritten by
the next deploy, so change the file instead.

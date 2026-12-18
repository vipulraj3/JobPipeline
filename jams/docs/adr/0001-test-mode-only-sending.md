# ADR 0001: Two switches guard sending; test mode is the default

**Status:** Accepted (superseded the original "test-mode-only" decision in Phase 25)

**Context:** JAMS can email recruiters and hiring managers on your behalf. A mistake (wrong
recipient, duplicate, runaway job) reaches real people and can't be undone.

Through Phase 24 there was exactly one send path and it was test-mode only. Phase 25 added hiring
manager outreach, which exists precisely to reach real people. For a while this ADR still claimed
every send path refused unless test mode was on, which was no longer true: outreach never consults
`JamsSettings.testMode()` at all. That gap is the thing this revision exists to close.

**Decision:** There are two independent send paths, with different guards. State them plainly.

| Path                                         | Classes                                                                                   | What stops it                                                        | Recipient                                                                                                  |
| -------------------------------------------- | ----------------------------------------------------------------------------------------- | -------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| Recruiter email (drafts, follow-ups, digest) | `GmailSender`, `OpsCenterController`, `EmailDraftService`, `FollowUpPlanner`, `JobDigest` | `JamsSettings.testMode()` must be on                                 | Test recipient or the connected mailbox. Never a recruiter.                                                |
| Hiring manager outreach                      | `OutreachPlanner`, `OutreachSender`, `OutreachSendJob`                                    | `Automation Enabled` **and** `Outreach Enabled`, both off by default | Your test recipient while `Send To Real Hiring Managers` is off; **the real hiring manager when it is on** |

`JamsSettings.testMode()` does **not** gate the outreach path. Turning it on does not make outreach
safe. The outreach switches are the only thing that matters there.

Guards that apply to outreach whatever the switches say:

- `Recruiter__c.Email_Verified__c` must be ticked, and ticking it is a deliberate per-record act.
  The CSV importer creates managers **unverified** (it can only check the format, not the address).
- `Recruiter__c.Opt_Out__c` is honoured absolutely.
- One email per manager per 30 days, one per company per run.
- `Daily Limit` (max 20) and the JAMS daily send cap, whichever is lower.
- "Run now" asks for confirmation and names who will be emailed.

**Consequences:** Going live is a checkbox, not a code change, so the checkbox has to be treated
with the seriousness of a release. Anyone reading the README or this ADR now learns that outreach
can reach real people and that test mode will not save them. The honest statement is the point: the
earlier version of this ADR was more reassuring and less true.

# JAMS Progress Tracker

| Phase | Name | Status |
|---|---|---|
| 1 | Requirements, feasibility, org and tooling | Done |
| 2 | Architecture and data model | Done |
| 3 | Org and VS Code setup | Done |
| 4 | Objects and fields | Done (Interview and Referral deferred to Phase 17) |
| 5 | Relationships, validation and security | Done |
| 6 | Apex and triggers | Done |
| 7 | Application lifecycle | Done |
| 8 | Dashboard LWC | Done |
| 9 | Explorer, Kanban and datatable | Done |
| 10 | Gmail OAuth | Done (refresh-token renewal verified) |
| 11 | Gmail API sending | Done |
| 12 | Resume files | Done |
| 13 | Email composer | Done (preview and save draft, no send button) |
| 14 | Thread sync and reply detection | Done (not scheduled) |
| 15 | Follow-ups | Done (drafts only, daily timer built, not scheduled) |
| 16 | Job discovery and import | In progress: CSV import (screen + engine) done, Remotive feed done (manual run), match score awaiting dry run. Next: Arbeitnow, Adzuna, daily important-jobs digest to my own mailbox |
| 17 | Interviews and referrals | Not started |
| 18 | Reports | Not started |
| 19 | Optional AI | Not started |
| 20 | Error handling, monitoring, retry (incl. approving and sending drafts) | Not started |
| 21 | Testing (real end-to-end test email to my test address) | Not started |
| 22 | Security review | Not started |
| 23 | Deployment and docs | Not started |

## Environment
- Org alias: jams-dev (Developer Edition)
- Repo: ~/JobPipeline, branch main, Salesforce project in jams/
- Org user time zone: Asia/Kolkata
- Apex tests: 175 passing at last deploy (186 expected after the match score step)
- Gmail app is in Testing mode: reconnect weekly (JAMS Gmail page, Authenticate)

## Current switches
- Automation Enabled: OFF
- Test Mode: ON
- Nothing is scheduled (ReplyCheckScheduler and FollowUpScheduler are built but not started)
- Real test email is deferred until all phases are built

## Safety rules (never change without approval)
- No deploy to org or live email automation without explicit approval
- No tokens, secrets or recruiter emails invented or logged
- Test emails go to my own test addresses only
- Job feeds credit their source and link back; nothing is applied to or emailed automatically
- International onsite jobs are not accepted; only remote jobs open to India count

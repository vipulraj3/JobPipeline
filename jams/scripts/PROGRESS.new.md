# JAMS Progress Tracker

| Phase | Name | Status |
|---|---|---|
| 1 | Requirements, feasibility, org and tooling | Done |
| 2 | Architecture and data model | Done |
| 3 | Org and VS Code setup | Done |
| 4 | Objects and fields | Done (Interview and Referral added in Phase 17) |
| 5 | Relationships, validation and security | Done |
| 6 | Apex and triggers | Done |
| 7 | Application lifecycle | Done |
| 8 | Dashboard LWC | Done |
| 9 | Explorer, Kanban and datatable | Done |
| 10 | Gmail OAuth | Done (refresh-token renewal verified) |
| 11 | Gmail API sending | Done |
| 12 | Resume files | Done (resume PDF attached automatically to sends) |
| 13 | Email composer | Done (preview and save draft; sending only via Ops Center approval) |
| 14 | Thread sync and reply detection | Done (scheduled every 4 hours) |
| 15 | Follow-ups | Done (drafts only, scheduled daily) |
| 16 | Job discovery and import | Done: CSV import, Remotive, Adzuna, match score, daily digest to my own mailbox. Arbeitnow skipped (no India jobs) |
| 17 | Interviews and referrals | Done (interview panel, timeline, referral board) |
| 18 | Reports | Done (6 report types, 8 reports, JAMS Overview dashboard) |
| 19 | Optional AI | Done as rule-based reply suggestions (no AI service, see ADR 0004) |
| 20 | Error handling, monitoring, retry (incl. approving and sending drafts) | Done (Ops Center, retries 15m/1h/4h, approve and test send) |
| 21 | Testing (real end-to-end test email to my test address) | Done (demo seed/check/cleanup 33/33 PASS; e2e email with resume PDF received) |
| 22 | Security review | Done (docs/phases/phase-22-security-review.md, PASS) |
| 23 | Deployment and docs | Done (README, ARCHITECTURE, OPERATIONS, ACTIVATION, ADRs 0001-0006) |
| 24 | India job sources and resume match | Done (Jooble India, JSearch / Google for Jobs, resume-based scoring) |

## Environment
- Org alias: jams-dev (Developer Edition)
- Repo: ~/JobPipeline, branch main, Salesforce project in jams/
- Org user time zone: Asia/Kolkata
- Apex tests: 304 passing at last deploy (2026-12-17)
- Gmail app is in Testing mode: reconnect weekly (JAMS Gmail page, Authenticate)
- API keys (Adzuna, Jooble, JSearch) live only in org custom settings, never in git

## Current switches (activated 2026-12-17)
- Automation Enabled: ON
- Test Mode: ON (emails go only to my test address)
- Scheduled: JobFeedScheduler (daily: Remotive > Adzuna > Jooble > JSearch > digest), ReplyCheckScheduler (every 4 hours), FollowUpScheduler (daily), RetryScheduler (hourly at :45)
- Off switch and unschedule commands: jams/docs/ACTIVATION.md

## Job sources
| Source | How | Limit |
|---|---|---|
| Remotive | Public API, remote jobs | Daily |
| Adzuna | Official API, India | Daily, keys in Adzuna Credential |
| Jooble | Official API, in.jooble.org | Daily, key in Job Feed Keys |
| JSearch | OpenWeb Ninja (Google for Jobs: LinkedIn, Naukri, Indeed, career pages), country=in | 1 request/day, free plan 200/month |
| CSV / alert emails | Manual import | As needed |

## Safety rules (never change without approval)
- No deploy to org or live email automation without explicit approval
- No tokens, secrets or recruiter emails invented or logged
- Test emails go to my own test addresses only
- Job feeds credit their source and link back; nothing is applied to or emailed automatically
- International onsite jobs are not accepted; only remote jobs open to India count
- No scraping of Naukri, LinkedIn or Indeed; only official APIs

## Next
- Turn on "Restrict access to custom settings" (Setup, Schema Settings)
- Delete duplicate "Resume v1 Test" resume records
- Watch Ops Center and the digest for the first week; tune ResumeProfile skills if needed
- Push to GitHub (private first)

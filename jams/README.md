# JAMS: Job Application Management System

A personal Salesforce app that finds Salesforce jobs, scores them, tracks applications, drafts
recruiter emails from templates, sends them through Gmail, notices replies, plans follow-ups and
tracks interviews and referrals. Built for one user in the `jams-dev` org.

**Safety:** read this before switching anything on.

- **Recruiter email** (drafts, follow-ups, the digest) is test-mode only. Every message goes to the
  test recipient (JAMS Test Setting) or your own mailbox, never to a recruiter.
- **Hiring manager outreach** (Phase 25) *can* email real people. It is off by default and needs
  three switches: `Automation Enabled`, `Outreach Enabled`, and `Send To Real Hiring Managers`.
  With the third on, emails go to the hiring manager. **JAMS test mode does not gate this path** —
  see [ADR 0001](docs/adr/0001-test-mode-only-sending.md).
- Outreach only emails a recruiter whose `Email Verified` box you have ticked yourself. The CSV
  importer deliberately creates managers unverified: it can check an address's format, not whether
  it is real or whether contacting that person is appropriate.
- All automation is off until you switch it on.

## What's in the app

| Tab / place | What it does |
|---|---|
| Dashboard | Counts, follow-ups due, replies, status breakdown, Gmail status |
| Opening Explorer | Search, filter and shortlist job openings; create application drafts |
| Import Openings | CSV import of openings, with duplicate detection |
| Pipeline | Kanban of applications by status |
| Interview Panel | Upcoming interviews, outcomes to record, round counts |
| Referral Board | Kanban of referral requests |
| Ops Center | Health, drafts to approve and test-send, emails to check, recent problems, retries |
| Job Application page | Email composer, interview timeline, reply suggestions |
| Reports / Dashboards | JAMS Reports folder (8 reports) and the JAMS Overview dashboard |

Background jobs (all off by default): daily job search (Remotive, Adzuna, then a digest to your own
mailbox), reply check every 4 hours, daily follow-up planner (drafts only), hourly retry runner.

## Repository layout

```
force-app/main/default/   Salesforce metadata (objects, Apex, LWC, pages, reports, permissions)
scripts/apex/             Demo seed / check / cleanup, end-to-end email test, security check
docs/                     Architecture, operations, activation checklist, ADRs, phase notes
```

## Deploy

`~/JobPipeline/deploy.sh --dry-run` validates and runs every JAMS test class without changing the
org; `~/JobPipeline/deploy.sh` deploys. The script discovers test classes itself, pins Node >= 22
(the Salesforce CLI needs it), and **exits non-zero on any failure** — an earlier version printed
errors and still exited 0, so a green run meant nothing.

Requires Node >= 22 and `@salesforce/cli` >= 2.162. Run `npm ci` in `jams/` for the LWC tooling.

## Try it with demo data

```bash
sf apex run --file scripts/apex/jams-demo-seed.apex -o jams-dev | grep JAMSDEMO      # create "ZZ JAMS Demo" records
sf apex run --file scripts/apex/jams-demo-check.apex -o jams-dev | grep JAMSCHECK    # 33 PASS/FAIL checks
sf apex run --file scripts/apex/jams-demo-cleanup.apex -o jams-dev | grep JAMSDEMO   # remove them
```

Demo data is anonymised: invented names starting "ZZ JAMS Demo" and `example.com` addresses only.
CI fails the build if a real personal address appears in a tracked file.

`scripts/apex/jams-e2e-prepare.apex` needs your own address set at the top of the file before it
will run; it deliberately ships blank.

## Where the keys live

| Key | Stored in | Seen by Apex? |
|---|---|---|
| Gmail OAuth | `Gmail_API` named credential | no |
| JSearch | `JAMS_JSearch` external credential, parameter `ApiKey` | no |
| Adzuna App Key, Jooble | `JAMS Credential` record `Default`, Encrypted Text | yes — their APIs need the key in the URL |
| Adzuna App Id | same record, plain text (a public identifier, not a secret) | yes |

The old `Adzuna Credential` and `Job Feed Keys` custom settings are no longer read by any code and
can be deleted in Setup. They held the keys in plain text, which is why they were replaced: a
custom setting cannot hold an Encrypted Text field at all.

## Docs

- [Architecture](docs/ARCHITECTURE.md)
- [Operations and troubleshooting](docs/OPERATIONS.md)
- [Activation checklist](docs/ACTIVATION.md)
- [Decisions (ADRs)](docs/adr/)
- [Phase 17: interviews and referrals](docs/phases/phase-17-interviews-referrals.md),
  [Phase 22: security review](docs/phases/phase-22-security-review.md)

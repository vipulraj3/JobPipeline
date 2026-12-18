# JAMS: Job Application Management System

I built this to run my own Salesforce job hunt inside Salesforce. It pulls openings from four job
APIs, scores each one against my resume, and tracks what happens next: the email I sent, whether
anyone replied, when to follow up, and how the interviews went.

It runs in a single org, `jams-dev`, for a single user. Nothing here is multi-tenant.

## Before you switch anything on

Two things in here send email, and they are not guarded the same way.

- **Recruiter email** (drafts, follow-ups, the digest) is test-mode only. Every message goes to the
  test recipient (JAMS Test Setting) or your own mailbox, never to a recruiter.
- **Hiring manager outreach** (Phase 25) _can_ email real people. It is off by default and needs
  three switches: `Automation Enabled`, `Outreach Enabled`, and `Send To Real Hiring Managers`.
  With the third on, emails go to the hiring manager. **JAMS test mode does not gate this path** —
  see [ADR 0001](docs/adr/0001-test-mode-only-sending.md).
- Outreach will only email a recruiter whose `Email Verified` box you ticked yourself. CSV import
  leaves that box clear on purpose. All it can tell is that an address is shaped like an address —
  not that someone reads it, and not that they would want to hear from you.

Everything else stays off until you turn it on.

## What's in the app

| Tab / place          | What it does                                                                       |
| -------------------- | ---------------------------------------------------------------------------------- |
| Dashboard            | Counts, follow-ups due, replies, status breakdown, Gmail status                    |
| Opening Explorer     | Search, filter and shortlist job openings; create application drafts               |
| Import Openings      | CSV import of openings, with duplicate detection                                   |
| Pipeline             | Kanban of applications by status                                                   |
| Interview Panel      | Upcoming interviews, outcomes to record, round counts                              |
| Referral Board       | Kanban of referral requests                                                        |
| Ops Center           | Health, drafts to approve and test-send, emails to check, recent problems, retries |
| Job Application page | Email composer, interview timeline, reply suggestions                              |
| Reports / Dashboards | JAMS Reports folder (8 reports) and the JAMS Overview dashboard                    |

Five background jobs sit behind all of this. Deploying the code does not start any of them; you
schedule each one yourself.

| Job                     | When           | What it does                                                                 |
| ----------------------- | -------------- | ---------------------------------------------------------------------------- |
| Daily job search        | 08:30          | Remotive, Adzuna, Jooble, JSearch in turn, then a digest to your own mailbox |
| Reply check             | every 4 hours  | Reads Gmail threads and records replies                                      |
| Follow-up planner       | daily          | Writes follow-up drafts; sends nothing                                       |
| Hiring manager outreach | weekdays 10:30 | The only job that can email someone else                                     |
| Retry runner            | hourly         | Re-runs failed reads only, never a send                                      |

## Repository layout

```
force-app/main/default/   Salesforce metadata (objects, Apex, LWC, pages, reports, permissions)
scripts/apex/             Demo seed / check / cleanup, end-to-end email test, security check
docs/                     Architecture, operations, activation checklist, ADRs, phase notes
```

## Deploy

`~/JobPipeline/deploy.sh --dry-run` validates and runs every test class without touching the org.
Drop the flag to deploy for real. It finds the test classes itself, picks a Node it can actually
run on, and exits non-zero the moment anything fails — a deploy error, one failing test, or a class
under 75% coverage.

You need Node 22 or newer and Salesforce CLI 2.162+. Run `npm ci` in `jams/` for the LWC tooling.

## Try it with demo data

```bash
sf apex run --file scripts/apex/jams-demo-seed.apex -o jams-dev | grep JAMSDEMO      # create "ZZ JAMS Demo" records
sf apex run --file scripts/apex/jams-demo-check.apex -o jams-dev | grep JAMSCHECK    # 33 PASS/FAIL checks
sf apex run --file scripts/apex/jams-demo-cleanup.apex -o jams-dev | grep JAMSDEMO   # remove them
```

Demo data is anonymised: invented names starting "ZZ JAMS Demo" and `example.com` addresses only.
CI fails the build if a real personal address appears in a tracked file.

`scripts/apex/jams-e2e-prepare.apex` ships with a blank recipient. Put your own address at the top
or it refuses to run.

## Where the keys live

| Key                    | Stored in                                                   | Seen by Apex?                            |
| ---------------------- | ----------------------------------------------------------- | ---------------------------------------- |
| Gmail OAuth            | `Gmail_API` named credential                                | no                                       |
| JSearch                | `JAMS_JSearch` external credential, parameter `ApiKey`      | no                                       |
| Adzuna App Key, Jooble | `JAMS Credential` record `Default`, Encrypted Text          | yes — their APIs need the key in the URL |
| Adzuna App Id          | same record, plain text (a public identifier, not a secret) | yes                                      |

The old `Adzuna Credential` and `Job Feed Keys` custom settings are dead now and safe to delete in
Setup. Don't move the keys back into a custom setting: a custom setting cannot hold an Encrypted
Text field, which is the whole reason they live on a record instead.

## Docs

- [Architecture](docs/ARCHITECTURE.md)
- [Operations and troubleshooting](docs/OPERATIONS.md)
- [Activation checklist](docs/ACTIVATION.md)
- [Decisions (ADRs)](docs/adr/)
- [Phase 17: interviews and referrals](docs/phases/phase-17-interviews-referrals.md),
  [Phase 22: security review](docs/phases/phase-22-security-review.md)

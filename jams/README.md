# JAMS: Job Application Management System

A personal Salesforce app that finds Salesforce jobs, scores them, tracks applications, drafts
recruiter emails from templates, sends them through Gmail, notices replies, plans follow-ups and
tracks interviews and referrals. Built for one user in the `jams-dev` org.

**Safety first:** sending is test-mode only. Every email goes to the test recipient (JAMS Test
Setting) or your own mailbox, never to a recruiter. Automation is off until you switch it on.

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

`~/JobPipeline/deploy.sh --dry-run` validates and runs the JAMS test classes without changing the
org; `~/JobPipeline/deploy.sh` deploys. Current state: 282 Apex tests, 0 failures.

## Try it with demo data

```bash
sf apex run --file scripts/apex/jams-demo-seed.apex -o jams-dev | grep JAMSDEMO      # create "ZZ JAMS Demo" records
sf apex run --file scripts/apex/jams-demo-check.apex -o jams-dev | grep JAMSCHECK    # 33 PASS/FAIL checks
sf apex run --file scripts/apex/jams-demo-cleanup.apex -o jams-dev | grep JAMSDEMO   # remove them
```

Demo data is anonymised: invented names starting "ZZ JAMS Demo" and `example.com` addresses only.

## Docs

- [Architecture](docs/ARCHITECTURE.md)
- [Operations and troubleshooting](docs/OPERATIONS.md)
- [Activation checklist](docs/ACTIVATION.md)
- [Decisions (ADRs)](docs/adr/)
- [Phase 17: interviews and referrals](docs/phases/phase-17-interviews-referrals.md),
  [Phase 22: security review](docs/phases/phase-22-security-review.md)

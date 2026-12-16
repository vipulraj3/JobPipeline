# JAMS Progress Tracker

| Phase | Name | Status |
|---|---|---|
| 1 | Requirements, feasibility, org and tooling | Done |
| 2 | Architecture and data model | Done (7 objects + settings metadata deployed) |
| 3 | Org and VS Code setup | Done |
| 4 | Objects and fields | Done (Interview and Referral deferred to Phase 17) |
| 5 | Relationships, validation and security | Done (6 validation rules, JAMS_User permission set) |
| 6 | Apex and triggers | Done (duplicate keys, 2 triggers) |
| 7 | Application lifecycle | Done (settings, business days, follow-up dates) |
| 8 | Dashboard LWC | Done (JAMS app, dashboard) |
| 9 | Explorer, Kanban and datatable | In progress (Step 1 Pipeline board deployed) |
| 10-23 | Gmail, follow-ups, reports, testing, deployment | Not started |

## Environment
- Org alias: jams-dev (Developer Edition, new private org)
- Limits seen: data storage 5 MB, API 15,000 per 24 h, custom objects max 400
- CLI: @salesforce/cli 2.159.x via /usr/local/bin/sf only (nvm copy removed)
- Repo: ~/JobPipeline, branch main, Salesforce project in jams/
- Org user time zone: Asia/Kolkata
- Apex tests: 37 passing

## Safety rules (never change without approval)
- No deploy to org or live email automation without explicit approval
- No tokens, secrets or recruiter emails invented or logged
- Test emails go to my own test addresses only

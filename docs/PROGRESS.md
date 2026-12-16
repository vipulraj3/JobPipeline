# JAMS Progress Tracker

| Phase | Name | Status |
|---|---|---|
| 1 | Requirements, feasibility, org and tooling | In progress (org + CLI connected, decisions recorded) |
| 2 | Architecture and data model | Not started |
| 3 | Org and VS Code setup | Not started |

## Environment
- Org alias: jams-dev (Developer Edition, new private org)
- Limits seen: data storage 5 MB, API 15,000 per 24 h, custom objects max 400
- CLI: @salesforce/cli 2.159.x via /usr/local/bin/sf only (nvm copy removed)
- Repo: ~/JobPipeline, branch main, Salesforce project in jams/

## Safety rules (never change without approval)
- No deploy to org or live email automation without explicit approval
- No tokens, secrets or recruiter emails invented or logged
- Test emails go to my own test addresses only
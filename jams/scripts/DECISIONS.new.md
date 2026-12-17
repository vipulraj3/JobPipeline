# Architecture Decisions

Detailed ADRs for the built system are in `jams/docs/adr/` (0001-0006). This file keeps the
project-level decisions in order.

## ADR-001: Custom Company__c and Recruiter__c objects
Status: Accepted (changed from standard Account/Contact on 2026-12-16).
Reason: already built, simpler to learn. Recruiter__c carries its own
Email__c, Phone__c, Company__c and Opt_Out__c fields.
(Superseded the first version: standard Account with record type Employer, and Contact.)

## ADR-002: Job intake from my own alert emails
Status: Accepted. Alerts are read from one Gmail label; jobs enter as
Verification Pending until I confirm the vacancy.

## ADR-003: AI drafting is human-triggered
Status: Accepted, then narrowed. Rule-based matching shipped first. Phase 19 was built as
rule-based reply suggestions with no AI service (see docs/adr/0004).

## ADR-004: Portal applications are submitted by me
Status: Accepted. JAMS tracks them; Gmail sending is used only when a real
recruiter address is known.

## Step 1 choices
- New private Developer Edition org (done)
- Personal gmail.com sending account; design cap of 20 sends per day
- MVP first, advanced features later

## ADR-005: Sending stays in test mode
Status: Accepted (2026-12-17). Every send goes to my test address and needs my click in
Ops Center. Sending to real recruiters needs a separate, reviewed code change (docs/adr/0001).

## ADR-006: Only failed reads are retried
Status: Accepted (Phase 20). Job feeds and reply checks retry after 15 min, 1 h, 4 h.
Sends and the digest are never retried automatically; unclear sends stay Needs Review (docs/adr/0003).

## ADR-007: End-to-end test with real resume
Status: Done (2026-12-17). One real email with my resume PDF was sent to my test address
from demo data, then the demo data was cleaned up.

## ADR-008: Activate after the India sources
Status: Accepted (2026-12-17). Automation turned ON and all 4 jobs scheduled after Phase 24,
with Test Mode still ON.

## ADR-009: Indian job sources through official APIs only
Status: Accepted (2026-12-17). Added Jooble (India) and JSearch (Google for Jobs, country=in).
JSearch covers listings first posted on LinkedIn, Naukri, Indeed and company sites.
Not used: scraping Naukri/LinkedIn/Indeed (no public API, against their terms), Careerjet
(needs the end user's IP). Keys live only in the org custom setting Job Feed Keys.

## ADR-010: Match Score includes resume fit
Status: Accepted (2026-12-17). ResumeProfile adds +3 per resume skill found (max +15),
+10 for fresher wording, -5 per specialist skill I don't have yet (max -10). Senior roles stay
capped at 40. The skill lists are edited in ResumeProfile.cls when my skills change.

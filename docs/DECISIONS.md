# Architecture Decisions

## ADR-001: Standard Account and Contact for Company and Recruiter
Status: Accepted. Account (record type Employer) = Company; Contact = Recruiter.

## ADR-002: Job intake from my own alert emails
Status: Accepted. Alerts are read from one Gmail label; jobs enter as
Verification Pending until I confirm the vacancy.

## ADR-003: AI drafting is human-triggered
Status: Accepted. Rule-based matching ships first. MCP cost in Developer
Edition still to verify.

## ADR-004: Portal applications are submitted by me
Status: Accepted. JAMS tracks them; Gmail sending is used only when a real
recruiter address is known.

## Step 1 choices
- New private Developer Edition org (done)
- Personal gmail.com sending account; design cap of 20 sends per day
- MVP first, advanced features later

## ADR-001: Custom Company__c and Recruiter__c objects
Status: Accepted (changed from standard Account/Contact on 2026-12-16).
Reason: already built, simpler to learn. Recruiter__c carries its own
Email__c, Phone__c, Company__c and Opt_Out__c fields.
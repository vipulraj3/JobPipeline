# Phase 25: Hiring manager outreach

Automatic, guard-railed emails to hiring managers you collect yourself.

## How it works

- **Import** a CSV (name, email, company) on the Outreach tab. Each row becomes a verified Recruiter.
  Company names are matched loosely ("Infosys" = "Infosys Limited").
- **Weekdays 10:30 (IST)** `OutreachScheduler` runs `OutreachPlanner`:
    1. **Follow-ups first:** an outreach application with no reply, whose follow-up date has come, gets
       one follow-up in the same Gmail thread ("Re: ..."). Never a second one.
    2. **New emails:** openings from the last 14 days with Match Score >= minimum (default 70), not yet
       applied to, at a company with a verified manager not emailed by outreach in the last 30 days.
       One email per manager and per company per run, using the "Initial Application" template, with your
       default resume PDF attached.
- Emails go out from `OutreachSendJob`, one Gmail call per background job.
- A reply (found by the reply check every 4 hours) marks the application Replied and stops the follow-up.

## Guardrails

| Guardrail                                                                        | Where                                                |
| -------------------------------------------------------------------------------- | ---------------------------------------------------- |
| Nothing runs unless Automation Enabled **and** Outreach Enabled are on           | JAMS Setting + Outreach Setting                      |
| Trial mode (default): every email goes to your JAMS test recipient               | Outreach Setting: Send To Real Hiring Managers = off |
| Max per day (default 10, never above 20) and never above the JAMS daily send cap | Outreach Setting: Daily Limit                        |
| Minimum Match Score (default 70)                                                 | Outreach Setting: Minimum Match Score                |
| One follow-up after N working days (default 3)                                   | Outreach Setting: Follow-up After Working Days       |
| Opted-out managers are never emailed                                             | Recruiter: Opt Out                                   |
| Switches are checked again right before each send                                | OutreachSender                                       |
| Unclear Gmail results become Needs Review and are never re-sent                  | OutreachSender                                       |

## Turning it on

1. Setup > Custom Settings > **Outreach Setting** > Manage > New (org default): tick **Outreach Enabled**.
   Leave **Send To Real Hiring Managers** unticked for a trial.
2. Make sure an active **Initial Application** and **Follow-up 1** template exist and a default
   resume has your PDF.
3. Import your CSV on the **Outreach** tab, then **Run now** (trial emails arrive at your test address).
4. Run `scripts/apex/jams-outreach-trial-cleanup.apex` to remove trial applications.
5. Tick **Send To Real Hiring Managers**, and click **Schedule weekdays 10:30** on the Outreach tab.

Turn it off any time by unticking Outreach Enabled.

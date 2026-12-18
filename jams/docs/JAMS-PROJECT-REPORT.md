# JAMS: Job Application Management System

### Project report: features, architecture and setup guide

**Platform:** Salesforce (Apex, Lightning Web Components, custom objects), Gmail API, job board APIs
**Status:** 26 phases built, 331 Apex tests passing, 0 failures
**Purpose:** A personal job-search assistant inside Salesforce. It finds Salesforce developer jobs in India, scores how well each one fits your resume, tracks every application, emails recruiters and hiring managers through your own Gmail with your resume attached, notices replies, follows up on time, and tracks interviews and referrals.

---

## Contents

1. What JAMS does, in one page
2. Feature list
3. Architecture
4. Data model
5. How each flow works
6. Background jobs
7. Match Score
8. Safety and security design
9. Code map
10. Setup guide for a new Salesforce org (for a friend)
11. Personalising it for a different person
12. Daily use
13. Limits and known gaps
14. Project history

---

## 1. What JAMS does, in one page

```
  Job boards (APIs)                 You                         Gmail
  Remotive / Adzuna /         ┌──────────────┐            ┌──────────────┐
  Jooble / JSearch  ──fetch──▶│   OPENINGS   │            │  Your inbox  │
  CSV import        ──────────▶  scored 0-100 │            │              │
                              └──────┬───────┘            └──────▲───────┘
                                     │ shortlist / outreach        │ send (resume attached)
                                     ▼                             │ read replies
                              ┌──────────────┐   drafts   ┌────────┴───────┐
                              │ APPLICATIONS │──────────▶│ COMMUNICATION  │
                              │ status flow  │◀──replies──│ LOGS (emails)  │
                              └──────┬───────┘            └────────────────┘
                                     ▼
                         Interviews · Referrals · Reports · Dashboard
```

Every morning JAMS pulls new Salesforce jobs from 4 official job APIs and scores each one against your resume. It emails you a digest of the best matches. When you shortlist a job, it drafts a personalised email from a template. After you approve the email, it sends it from your Gmail with your resume PDF attached. Every 4 hours it checks Gmail for replies and suggests what each reply means, such as interview, rejection or more information needed. When a recruiter doesn't reply, it creates follow-up drafts on schedule.

**Hiring manager outreach** (optional) goes one step further. You import a CSV of hiring managers. On weekdays JAMS emails each manager whose company has a strongly matching opening, then sends one follow-up after 3 working days if there's no reply. It runs within daily limits and starts in trial mode.

---

## 2. Feature list

### Job discovery

- **4 job sources, all through official APIs:**
    - Remotive: remote jobs
    - Adzuna India
    - Jooble India
    - JSearch: Google for Jobs, which covers LinkedIn, Naukri, Indeed and company career pages
- **CSV import** of openings, with duplicate detection.
- **Duplicate key** (company + title + location), so the same job from two sources is saved once.
- **Location filter:** jobs in India, or remote jobs open to India. International onsite jobs are rejected.
- **Daily digest email** to your own mailbox with the best new matches.
- Each source gets credit and a link back to the original posting.

### Scoring

- **Match Score (0 to 100)** for every opening, combining:
    - Salesforce skills
    - location
    - experience
    - your resume's skills
    - fresher-friendly wording
    - penalties for specialist and non-Salesforce tech
- **Preferred companies** get a bonus. Set them in JAMS Setting.

### Applications

- **Pipeline Kanban** by status: Draft Prepared, Applied, Follow-up Due, Replied, Interview, Offer, Rejected, Withdrawn, Closed.
- **Lifecycle automation:** setting an application to Applied fills in the follow-up dates. A reply, interview or closed status clears them.
- **Business-day calculator** for follow-up timing, which skips weekends.

### Email

- **Email templates** with placeholders: `{{Recruiter_First_Name}}`, `{{Company}}`, `{{Job_Title}}`, `{{Candidate_Name}}`.
- **Email composer** on the application page, to preview and save a draft.
- **Gmail sending** through the Gmail API, with the **resume PDF attached automatically**.
- **Threaded follow-ups:** each follow-up is sent as a reply in the same Gmail thread.
- **Reply detection** every 4 hours. It reads Gmail thread headers only and saves each new reply once.
- **Reply suggestions:** a rule-based classifier suggests Interview, Rejection, Info Request, Auto-reply and similar categories. You accept or dismiss each suggestion.
- **Follow-up planner:** creates Follow-up 1 and Follow-up 2 drafts when they're due.

### Hiring manager outreach

- Import hiring managers from CSV (Name, Email, Company). Company names are matched loosely, so "Infosys Ltd" matches "Infosys".
- Automatic weekday emails to managers whose company has an opening that scores 70 or more.
- One follow-up after 3 working days, in the same thread.
- Guardrails:
    - daily limit
    - one email per company per run
    - no recontact within 30 days
    - opt-out respected
    - trial mode that sends everything to your test address first

### Interviews and referrals

- **Interview panel** shows upcoming rounds and outcomes still to record.
- **Interview timeline** on each application.
- **Referral board** (Kanban) tracks referral requests.

### Monitoring and operations

- **Ops Center** shows:
    - health of Gmail, jobs and switches
    - drafts to approve
    - emails to check
    - recent problems
    - retries
- **Integration log** records every warning and error.
- **Automatic retries** for temporary failures: after 15 minutes, 1 hour and 4 hours.
- **Dashboard** shows:
    - a hero greeting
    - KPI cards
    - top matches with score rings
    - pipeline bars
    - openings by source (donut chart)
    - upcoming interviews
- **8 reports + "JAMS Overview" dashboard**: pipeline by status, applications by channel, follow-ups due, email activity, interview outcomes, open referrals, openings by source, integration errors.

---

## 3. Architecture

### Layers

| Layer            | What's in it                                                                                       |
| ---------------- | -------------------------------------------------------------------------------------------------- |
| **UI**           | 12 Lightning Web Components on Lightning app pages, in the **JAMS** app                            |
| **Controllers**  | `@AuraEnabled` Apex classes, one per screen                                                        |
| **Services**     | Scoring, templates, email building, Gmail calls, reply reading, planners                           |
| **Async**        | Schedulable classes start Queueable jobs. Callouts run in Queueables.                              |
| **Triggers**     | Before-save logic for openings, applications, interviews and communication logs                    |
| **Data**         | 11 custom objects + 1 custom metadata type + 4 custom settings                                     |
| **Integrations** | Gmail API (named credential `Gmail_API`), Remotive, Adzuna, Jooble, JSearch (remote site settings) |

### Main design decisions (ADRs)

| #       | Decision                                                                                                   | Why                                                                                |
| ------- | ---------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------- |
| 001     | Test mode for all sending                                                                                  | Nothing reaches a real recruiter until you choose.                                 |
| 002     | Gmail through a Named Credential                                                                           | Salesforce stores and refreshes OAuth tokens. Apex never sees them.                |
| 003     | Idempotent sends, no automatic resend                                                                      | One idempotency key means at most one send. Unclear results become "Needs Review". |
| 004     | Rule-based reply suggestions, no AI service                                                                | Free and private, and its results can be predicted.                                |
| 005     | User-mode Apex (`WITH USER_MODE`, `with sharing`)                                                          | Respects field and object permissions.                                             |
| 006     | Settings in custom metadata                                                                                | Settings are version-controlled and deployed with the code.                        |
| 007–010 | India feeds through official APIs, resume-based scoring, keys in custom settings, outreach with guardrails | No scraping, and secrets stay out of git.                                          |

### Technical patterns

- **No callout after DML** in the same transaction. Logs are written after the callouts.
- **One Queueable per send**, chaining the next one, so a failure only affects one email.
- **Feed chain:** Remotive → Adzuna → Jooble → JSearch → Digest. Each step is its own Queueable.
- **Throttle:** each feed fetches at most once per 20 hours, tracked with Integration Log entries.
- **Every job re-checks the Automation switch** when it runs, so one switch stops everything.

---

## 4. Data model

| Object                 | Purpose                                                                                                                | Key relationships                             |
| ---------------------- | ---------------------------------------------------------------------------------------------------------------------- | --------------------------------------------- |
| `Company__c`           | Employer                                                                                                               |                                               |
| `Recruiter__c`         | Recruiter or hiring manager: email, verified flag, source, opt-out                                                     | → Company                                     |
| `Job_Opening__c`       | A discovered job: source, URL, location, experience, Match Score, duplicate key, status                                | → Company, Recruiter                          |
| `Job_Application__c`   | Your application: status, channel, applied date, follow-up dates and count, Outreach flag                              | → Opening, Company, Recruiter, Resume Version |
| `Communication_Log__c` | Every email (draft, sent, reply): status, subject, body, Gmail ids, idempotency key, test-mode flag, suggestion fields | master-detail → Application                   |
| `Email_Template__c`    | Subject and body with placeholders, by type (Initial Application, Follow-up 1, Follow-up 2)                            |                                               |
| `Resume_Version__c`    | Resume record. The PDF in its Files is attached to emails. One is marked default.                                      |                                               |
| `Interview__c`         | Interview rounds: date, status, result, notes                                                                          | → Application                                 |
| `Referral__c`          | Referral requests and their status                                                                                     | → Company, Opening, Application               |
| `Integration_Log__c`   | Warnings and errors, retry count, next retry time                                                                      | → Application                                 |

**Settings**

| Setting                                | Type            | Holds                                                                                                                                   |
| -------------------------------------- | --------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| `JAMS_Setting__mdt` (record "Default") | Custom metadata | Automation on/off, Test Mode, Daily Send Cap (20), follow-up timing (5 business days, then 7 calendar days, max 2), preferred companies |
| `JAMS_Test_Setting__c`                 | Custom setting  | Test recipient email                                                                                                                    |
| `Job_Feed_Key__c`                      | Custom setting  | Jooble key, JSearch key                                                                                                                 |
| `Adzuna_Credential__c`                 | Custom setting  | Adzuna App Id, App Key                                                                                                                  |
| `Outreach_Setting__c`                  | Custom setting  | Outreach Enabled, Send To Real Hiring Managers, Daily Limit, Minimum Match Score, Follow-up After Working Days                          |

---

## 5. How each flow works

### 5.1 Find jobs (daily 8:30 AM)

1. `JobFeedScheduler` starts `JobFeedJob`.
2. Each feed (`RemotiveFeed`, `AdzunaFeed`, `JoobleFeed`, `JSearchFeed`) calls its API and keeps complete, relevant postings. Relevant means a Salesforce job, located in India or remote and open to India.
3. `FeedOpeningSaver` saves new openings as **Verification Pending**.
4. The opening trigger builds the duplicate key and calculates the **Match Score**.
5. `JobDigest` emails you the best new matches.

### 5.2 Apply

1. In **Openings**, shortlist a job and create an application draft.
2. `EmailComposer` fills in the Initial Application template, and `EmailDraftService` saves a **Draft** log. Only one live email of each type is allowed per application.
3. In **Ops Center**, approve the draft.
4. `GmailSender` builds the MIME message, attaches the default resume PDF and calls Gmail once. The result is **Sent**, **Failed** or **Needs Review**.

### 5.3 Replies (every 4 hours)

1. `ReplyDetector` reads the Gmail threads of sent emails.
2. Each new inbound message is saved once as an inbound Communication Log.
3. A real reply moves the application to **Replied**. `ReplyClassifier` suggests a category, and you confirm it on the application page.

### 5.4 Follow-ups (daily 9:10 AM)

`FollowUpPlanner` finds applications that are Applied or Follow-up Due, have no reply and are past their follow-up date. It creates Follow-up drafts, which you approve. It never sends on its own.

### 5.5 Hiring manager outreach (weekdays 10:30 AM, optional)

1. `OutreachPlanner` checks the switches and the daily budget.
2. **Follow-ups first:** for outreach applications with no reply after N working days, it creates one follow-up in the same thread.
3. **New emails:** for openings from the last 14 days with a score of at least 70 that you haven't applied to, it finds a verified manager at the same company who hasn't been contacted in 30 days. It creates the application and an **Approved** email log.
4. `OutreachSendJob` sends them one by one through `OutreachSender`, which checks the switches again before each send. In trial mode every email goes to your test address.

### 5.6 Monitoring

Problems go to `Integration_Log__c`. Read-only steps that fail get retried by `RetryService` (hourly runner, 3 tries). The Ops Center shows all of this.

---

## 6. Background jobs

| Job                 | Schedule (India time)       | Cron                        |
| ------------------- | --------------------------- | --------------------------- |
| JobFeedScheduler    | Daily 8:30 AM               | `0 30 8 * * ?`              |
| ReplyCheckScheduler | Every 4 h (00:15, 04:15, …) | `0 15 0,4,8,12,16,20 * * ?` |
| FollowUpScheduler   | Daily 9:10 AM               | `0 10 9 * * ?`              |
| RetryScheduler      | Hourly at :45               | hourly                      |
| OutreachScheduler   | Weekdays 10:30 AM           | `0 30 10 ? * MON-FRI`       |

---

## 7. Match Score

| Rule                                                                                                                         | Points            |
| ---------------------------------------------------------------------------------------------------------------------------- | ----------------- |
| Salesforce development skills in the posting (Apex, LWC, Salesforce)                                                         | +30               |
| Location fit (India city / remote India)                                                                                     | up to +15         |
| Experience fit                                                                                                               | up to +10         |
| Preferred company                                                                                                            | bonus             |
| Each resume skill found (Triggers, SOQL, Async Apex, Flows, Experience Cloud, REST, Git …)                                   | +3 each, max +15  |
| Fresher-friendly wording (fresher, trainee, entry level, 0–2 years)                                                          | +10               |
| Salesforce specialist areas not on the resume (CPQ, OmniStudio, Marketing Cloud, MuleSoft, Field Service …)                  | −5 each, max −10  |
| Non-Salesforce tech (AWS, Azure, GCP, Python, .NET, Java backend, Node, React/Angular/Vue, DevOps, SAP/ServiceNow/Workday …) | −10 each, max −30 |

The final score is limited to 0–100. The resume skill lists are in `ResumeProfile.cls`.

---

## 8. Safety and security design

- **Test mode** is on by default. Every normal send goes to the test recipient.
- **Outreach trial mode** sends to the test recipient until "Send To Real Hiring Managers" is ticked.
- **Idempotency:** each email has a unique key, so it can be sent at most once. Unknown results are never resent automatically.
- **Caps:** a daily send cap of 20 across all sends, and an outreach daily limit of 10 (max 20).
- **Automation switch:** every job checks it when it runs.
- **Secrets:**
    - Gmail OAuth tokens live in the named credential.
    - API keys live in custom settings, never in code, git or logs.
- **Apex security:** `with sharing`, `WITH USER_MODE` queries and user-mode DML.
- **Permission set `JAMS_User`** grants access to JAMS objects, fields, classes and tabs.
- **Official APIs only.** No scraping of LinkedIn, Naukri or Indeed.

---

## 9. Code map

**Feeds:** `RemotiveFeed`, `AdzunaFeed`, `JoobleFeed`, `JSearchFeed`, `FeedOpeningSaver`, `JobFeedJob`, `JobFeedScheduler`, `JobDigest`, `JobCsvImporter`
**Scoring:** `JobScorer`, `ResumeProfile`, `DuplicateKeyBuilder`, `JobOpeningTriggerHandler`
**Applications:** `JobApplicationTriggerHandler`, `ApplicationLifecycle`, `BusinessDayCalculator`, `ApplicationDraftController`, `PipelineController`
**Email:** `TemplateRenderer`, `EmailComposer`, `EmailDraftService`, `MimeMessageBuilder`, `ResumeFileService`, `GmailConnection`, `GmailSender`, `GmailThreadReader`
**Replies and follow-ups:** `ReplyDetector`, `ReplyCheckJob`, `ReplyCheckScheduler`, `ReplyClassifier`, `CommunicationLogSuggester`, `ReplySuggestionController`, `FollowUpPlanner`, `FollowUpScheduler`
**Outreach:** `OutreachConfig`, `RecruiterCsvImporter`, `OutreachPlanner`, `OutreachSendJob`, `OutreachSender`, `OutreachScheduler`, `OutreachController`
**Interviews and referrals:** `InterviewTriggerHandler`, `InterviewPanelController`, `InterviewTimelineController`, `ReferralBoardController`
**Ops and UI:** `OpsCenterController`, `RetryService`, `RetryScheduler`, `DashboardController`, `DashboardInsightsController`, `OpeningExplorerController`, `JamsSettings`

**LWCs:** `jamsDashboard`, `jamsOpeningExplorer`, `jamsCsvImport`, `jamsPipelineBoard`, `jamsEmailComposer`, `jamsGmailStatus`, `jamsReplySuggestions`, `jamsInterviewPanel`, `jamsInterviewTimeline`, `jamsReferralBoard`, `jamsOpsCenter`, `jamsOutreach`

**Repository layout**

```
JobPipeline/
├── deploy.sh                 dry run (--dry-run) or deploy, runs the JAMS tests
└── jams/
    ├── force-app/main/default/   objects, classes, triggers, lwc, flexipages, tabs, reports, permission set
    ├── scripts/apex/             demo seed/check/cleanup, e2e test, security check, outreach cleanup, rescore
    └── docs/                     ARCHITECTURE, OPERATIONS, ACTIVATION, RUNBOOK, ADRs, phase notes
```

---

## 10. Setup guide for a new Salesforce org

This takes about 1–2 hours. Do the steps in order.

### Step 1: Tools

- Install the **Salesforce CLI** (`sf`), **Git** and **VS Code** with the Salesforce Extension Pack.
- Create a free **Salesforce Developer Edition** org at developer.salesforce.com/signup.
- In the org, set your user's time zone to **(GMT+05:30) India Standard Time**.

### Step 2: Get the code and connect the org

```bash
git clone https://github.com/vipulraj3/JobPipeline.git
cd JobPipeline/jams
sf org login web -a jams-dev          # deploy.sh uses this alias
```

### Step 3: Make it safe before the first deploy

Open `force-app/main/default/customMetadata/JAMS_Setting.Default.md-meta.xml` and set:

- `Automation_Enabled__c` = **false**
- `Test_Mode__c` = **true**
- `Preferred_Companies__c` = your own list, or empty

Then delete or edit any scripts in `scripts/apex/` that contain someone else's email address.

### Step 4: Deploy

```bash
cd ..
chmod +x deploy.sh
./deploy.sh --dry-run      # must say Succeeded, failures: 0
./deploy.sh
sf org assign permset -n JAMS_User -o jams-dev
```

In the App Launcher, open the **JAMS** app.

### Step 5: Connect Gmail

JAMS calls Gmail through a Named Credential called **`Gmail_API`**. This isn't in the repo because it holds OAuth details, so create it by hand:

1. **Google Cloud Console** (console.cloud.google.com):
    - Create a project and enable the **Gmail API**.
    - Configure the **OAuth consent screen**: External, Testing mode, and add your Gmail address as a test user.
    - Create an **OAuth client ID** of type _Web application_. You'll add the redirect URI in step 3 below.
2. **Salesforce Setup > Auth. Providers > New**, provider type **Google**:
    - Paste the client ID and secret.
    - Default scopes: `openid https://www.googleapis.com/auth/gmail.send https://www.googleapis.com/auth/gmail.readonly`
    - Save, then copy the **Callback URL**.
3. In Google Cloud, add that Callback URL to the OAuth client's **Authorised redirect URIs**.
4. **Setup > Named Credentials > External Credentials > New**:
    - Authentication protocol: OAuth 2.0, Browser Flow, using the Auth. Provider above, with the same scopes.
    - Add a **Named Principal**.
5. **Setup > Named Credentials > New**:
    - Name `Gmail_API`, URL `https://gmail.googleapis.com`, using that external credential.
    - Tick "Generate Authorization Header" and allow formulas in the HTTP header.
6. In the permission set **JAMS_User**, open **External Credential Principal Access** and add the principal.
7. Back on the External Credential, use the principal's **Authenticate** action and sign in with Google.
8. In JAMS **Ops Center**, click **Check Gmail**. It should show your address.

> While the Google app is in Testing mode, the token expires about **every 7 days**. Re-authenticate weekly.

### Step 6: API keys for job feeds

| Feed              | Get a key                   | Save it in                                                                       |
| ----------------- | --------------------------- | -------------------------------------------------------------------------------- |
| Remotive          | No key needed               |                                                                                  |
| Adzuna (optional) | developer.adzuna.com        | Setup > Custom Settings > **Adzuna Credential** > Manage > New (App Id, App Key) |
| Jooble            | jooble.org/api/about        | Setup > Custom Settings > **Job Feed Key** > Manage > New (Jooble Key)           |
| JSearch           | OpenWeb Ninja (JSearch API) | Same record (JSearch Key)                                                        |

Remote site settings for these hosts are already deployed.

### Step 7: Your data

1. **Test recipient:** Setup > Custom Settings > **JAMS Test Setting** > Manage > New. Use a second email address of your own.
2. **Resume:** in the **Resume Versions** tab, create a record, tick **Default**, and upload your resume **PDF (under 1 MB)** in its Files.
3. **Email templates:** in the **Email Templates** tab, create 3 active templates with types _Initial Application_, _Follow-up 1_ and _Follow-up 2_, using the placeholders from section 2.

### Step 8: Org settings

- Setup > Deployment Settings: tick **"Allow deployments of components when corresponding Apex jobs are pending or in progress"**.
- Setup > Schema Settings: turn on **Restrict access to custom settings**.
- Turn on MFA for your Salesforce and Google accounts.

### Step 9: Test it

```bash
cd jams
sf apex run --file scripts/apex/jams-demo-seed.apex  -o jams-dev | grep JAMSDEMO
sf apex run --file scripts/apex/jams-demo-check.apex -o jams-dev | grep JAMSCHECK    # all PASS
sf apex run --file scripts/apex/jams-demo-cleanup.apex -o jams-dev | grep JAMSDEMO
```

Then create one application yourself, approve its draft in Ops Center, and check that the email with your resume arrives at your test address.

### Step 10: Switch it on

1. Set `Automation_Enabled__c` to **true** in the JAMS Setting file, then dry run and deploy. Keep Test Mode true.
2. Schedule the jobs:

```bash
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+JobFeedScheduler.scheduleDaily());"            | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+ReplyCheckScheduler.scheduleEveryFourHours());" | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+FollowUpScheduler.scheduleDaily());"            | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+RetryScheduler.scheduleHourly());"              | sf apex run -o jams-dev | grep JAMSACT
```

3. The next morning you should get the digest, and new openings appear on the Dashboard.

### Step 11 (optional): Hiring manager outreach

1. Setup > Custom Settings > **Outreach Setting** > Manage > New:
    - Outreach Enabled ✔
    - Send To Real Hiring Managers ✘ (trial)
    - Daily Limit 3
    - Follow-up After Working Days 3
    - Minimum Match Score 70
2. Make a CSV (exported as real CSV, with the header as the first line):
    ```
    Name,Email,Company
    Priya Sharma,priya@company.com,Infosys
    ```
    The company must match a company of an opening that scores 70 or more.
3. On the **Outreach** tab, import the CSV and click **Run now**. Check that the trial emails arrived at your test address.
4. Run `scripts/apex/jams-outreach-trial-cleanup.apex`. Then tick **Send To Real Hiring Managers**, set Daily Limit to 10, and click **Schedule weekdays 10:30**.

---

## 11. Personalising it for a different person

| What                          | Where                                                                  |
| ----------------------------- | ---------------------------------------------------------------------- |
| Your skills (bonus points)    | `RESUME_SKILLS` in `ResumeProfile.cls`                                 |
| Skills you lack (penalties)   | `GAP_SKILLS` and `OFF_STACK_SKILLS` in `ResumeProfile.cls`             |
| Search keywords and locations | `JoobleFeed`, `JSearchFeed`, `AdzunaFeed` (query strings near the top) |
| Preferred companies           | `Preferred_Companies__c` in the JAMS Setting                           |
| Your name in emails           | Comes from your Salesforce user name (`{{Candidate_Name}}`)            |
| Email wording                 | Email Templates tab                                                    |
| Follow-up timing and send cap | JAMS Setting file, and Outreach Setting                                |

After changing scoring rules, rescore the existing openings:
`sf apex run -o jams-dev -f scripts/apex/jams-rescore-openings.apex`

---

## 12. Daily use

1. **Dashboard:** new openings, top matches, follow-ups due, interviews.
2. **Openings:** shortlist, then create an application.
3. **Ops Center:** approve drafts, check "Emails to check" and errors.
4. **Application page:** confirm reply suggestions and log interviews.
5. **Outreach tab:** what went out to hiring managers.

The full runbook with troubleshooting is in `docs/RUNBOOK.md`.

---

## 13. Limits and known gaps

- **Gmail token** expires weekly while the Google app is in Testing mode. Publishing the app needs Google verification.
- **JSearch free plan:** 200 requests a month. JAMS uses 1 request a day (10 jobs).
- **Gmail sending limits:** stay well under them. The JAMS caps (20/day overall, 10/day outreach) keep you safe.
- **Reply classifier** is rule-based. It suggests a category and you confirm it.
- **Hiring manager emails** come from you (CSV). JAMS does not look up or guess email addresses.
- **Developer Edition** limits: 5 MB data storage and daily API limits. That's plenty for one person.

---

## 14. Project history

| Phase | What was built                                                  |
| ----- | --------------------------------------------------------------- |
| 1–3   | Requirements, architecture, org and tooling setup               |
| 4–5   | Objects, fields, relationships, validation, security            |
| 6–7   | Apex, triggers, application lifecycle                           |
| 8–9   | Dashboard, Opening Explorer, Pipeline Kanban                    |
| 10–12 | Gmail OAuth, Gmail API sending, resume PDF attachments          |
| 13    | Email composer and templates                                    |
| 14–15 | Reply detection (every 4 h), follow-up drafts                   |
| 16    | Job discovery: CSV, Remotive, Adzuna, Match Score, daily digest |
| 17    | Interviews and referrals                                        |
| 18    | Reports and the JAMS Overview dashboard                         |
| 19    | Rule-based reply suggestions                                    |
| 20    | Ops Center, error handling, retries, approve and send           |
| 21    | Demo data, 33 automated checks, real end-to-end email test      |
| 22    | Security review                                                 |
| 23    | Documentation and activation                                    |
| 24    | India feeds (Jooble, JSearch) and resume-based scoring          |
| 25    | Dashboard redesign and hiring manager outreach                  |
| 26    | Salesforce-only scoring (non-Salesforce tech penalised)         |

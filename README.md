<p align="center">
  <img src=".github/assets/banner.svg" alt="JAMS: Job Application Management System on Salesforce" width="100%"/>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Salesforce-Platform-00A1E0?logo=salesforce&logoColor=white" alt="Salesforce"/>
  <img src="https://img.shields.io/badge/Apex-API%2068.0-0176D3" alt="Apex"/>
  <img src="https://img.shields.io/badge/LWC-12%20components-032D60" alt="LWC"/>
  <img src="https://img.shields.io/badge/Gmail%20API-OAuth%202.0-EA4335?logo=gmail&logoColor=white" alt="Gmail API"/>
  <img src="https://img.shields.io/badge/Apex%20tests-334%20passing-2EA44F" alt="Apex tests"/>
  <img src="https://img.shields.io/badge/LWC%20tests-7%20passing-2EA44F" alt="LWC tests"/>
  <img src="https://img.shields.io/badge/phases-26%20complete-8A2BE2" alt="Phases"/>
</p>

<p align="center">
  <b>A personal job-search assistant built natively on Salesforce.</b><br/>
  It finds Salesforce developer jobs in India, scores them against your resume, emails recruiters from your Gmail
  with your resume attached, catches replies, follows up on time and tracks every interview.
</p>

<p align="center">
  <a href="#-features">Features</a> ·
  <a href="#-architecture">Architecture</a> ·
  <a href="#-how-it-works">How it works</a> ·
  <a href="#-match-score">Match Score</a> ·
  <a href="#-quick-start">Quick start</a> ·
  <a href="#-documentation">Docs</a>
</p>

---

## 📸 Preview

<p align="center">
  <img src=".github/assets/dashboard.png" alt="JAMS dashboard" width="90%"/>
  <br/><sub>JAMS Dashboard: KPIs, top matches with score rings, pipeline by status, openings by source and upcoming interviews.</sub>
</p>

---

## ✨ Features

<table>
<tr>
<td width="50%" valign="top">

### 🔎 Job discovery
- **4 official job APIs:** Remotive, Adzuna India, Jooble India and JSearch (Google for Jobs)
- CSV import with **duplicate detection**
- India and remote-India location filter
- **Daily digest** of the best new matches

### 🎯 Match scoring
- **Match Score 0–100** for every opening
- Bonus for resume skills and fresher-friendly roles
- Penalty for non-Salesforce stacks (AWS, Python, .NET …)
- Preferred-company bonus

### 📬 Gmail automation
- Templates with `{{placeholders}}`
- **Resume PDF attached automatically**
- Threaded follow-ups in the same conversation
- Reply detection every 4 hours

</td>
<td width="50%" valign="top">

### 🤝 Hiring manager outreach
- Import managers from CSV
- Weekday emails for openings that score 70+
- One polite follow-up after 3 working days
- Daily limits, a 30-day no-recontact rule and **trial mode**

### 🧠 Reply handling
- Rule-based classifier: Interview, Rejection, Info Request, Auto-reply…
- You accept or dismiss each suggestion

### 🛠️ Ops & insights
- **Ops Center:** approvals, health, errors and retries
- Automatic retries after 15 min, 1 h and 4 h
- Pipeline Kanban, interview panel, referral board
- 8 reports + the *JAMS Overview* dashboard

</td>
</tr>
</table>

---

## 🏗️ Architecture

```mermaid
flowchart LR
    subgraph EXT["🌐 External APIs"]
        R[Remotive]
        A[Adzuna]
        J[Jooble]
        S[JSearch]
        G[(Gmail API)]
    end

    subgraph SF["☁️ Salesforce org"]
        direction TB
        subgraph UI["🖥️ Lightning Web Components"]
            D[Dashboard]
            OE[Opening Explorer]
            PB[Pipeline Board]
            OC[Ops Center]
            OR[Outreach]
        end
        subgraph SVC["⚙️ Apex services"]
            FEED[Feed jobs<br/>Queueable chain]
            SCORE[JobScorer +<br/>ResumeProfile]
            MAIL[EmailComposer<br/>GmailSender]
            REPLY[ReplyDetector<br/>ReplyClassifier]
            PLAN[FollowUpPlanner<br/>OutreachPlanner]
        end
        subgraph DATA["🗄️ Data"]
            O[(Job Openings)]
            AP[(Applications)]
            CL[(Communication Logs)]
            RC[(Recruiters)]
        end
        CRON{{⏰ Schedulers}}
    end

    R & A & J & S --> FEED --> O
    O --> SCORE --> O
    UI <--> SVC
    CRON --> FEED & REPLY & PLAN
    PLAN --> CL
    MAIL --> CL
    MAIL -- "Named Credential<br/>OAuth 2.0" --> G
    S -. "Named Credential<br/>API key" .-> FEED
    G --> REPLY --> CL --> AP
    RC --> PLAN
```

| Layer | What's inside |
|---|---|
| **UI** | 12 Lightning Web Components on Lightning app pages in the **JAMS** app |
| **Services** | Scoring, template rendering, MIME building, Gmail send and read, planners, classifiers |
| **Async** | Schedulable classes → Queueable chains with callouts, one send per job |
| **Data** | 11 custom objects, 1 custom metadata type, 4 custom settings (2 of them legacy, no longer read) |
| **Security** | `with sharing` everywhere, `WITH USER_MODE` on every query and DML bar one documented `SYSTEM_MODE` credential read, named credentials for Gmail and JSearch, Encrypted Text for the remaining keys, no View All / Modify All |

---

## 🔄 How it works

### Daily timeline (India time)

```mermaid
gantt
    title A day in JAMS
    dateFormat HH:mm
    axisFormat %H:%M
    section Discovery
    Fetch 4 feeds, score, send digest   :08:30, 20m
    section Follow-ups
    Plan follow-up drafts               :09:10, 10m
    section Outreach (weekdays)
    Email hiring managers               :10:30, 20m
    section Replies
    Reply check                         :00:15, 10m
    Reply check                         :04:15, 10m
    Reply check                         :08:15, 10m
    Reply check                         :12:15, 10m
    Reply check                         :16:15, 10m
    Reply check                         :20:15, 10m
```

### Sending an email

```mermaid
sequenceDiagram
    autonumber
    actor You
    participant OC as Ops Center
    participant GS as GmailSender (Queueable)
    participant RF as ResumeFileService
    participant GM as Gmail API
    participant CL as Communication Log

    You->>OC: Approve draft
    OC->>GS: Enqueue send (idempotency key)
    GS->>GS: Check test mode, resume and daily cap
    GS->>RF: Fetch default resume PDF
    GS->>GM: messages.send (MIME + attachment)
    alt 200 OK
        GM-->>GS: message id, thread id
        GS->>CL: Status = Sent ✅
    else 5xx / timeout
        GS->>CL: Status = Needs Review ⚠️ (never auto-resent)
    else other error
        GS->>CL: Status = Failed ❌
    end
```

### Application lifecycle

```mermaid
stateDiagram-v2
    direction LR
    [*] --> DraftPrepared: Shortlist / Outreach
    DraftPrepared --> Applied: Email sent
    Applied --> FollowUpDue: No reply by due date
    FollowUpDue --> Applied: Follow-up sent
    Applied --> Replied: Reply detected
    FollowUpDue --> Replied: Reply detected
    Replied --> Interview: Interview scheduled
    Interview --> Offer
    Interview --> Rejected
    Replied --> Rejected
    Offer --> [*]
    Rejected --> [*]
    Applied --> Withdrawn
    Withdrawn --> [*]
```

### Data model

```mermaid
erDiagram
    COMPANY ||--o{ RECRUITER : employs
    COMPANY ||--o{ JOB_OPENING : posts
    JOB_OPENING ||--o{ JOB_APPLICATION : "applied via"
    RECRUITER ||--o{ JOB_APPLICATION : "contacted on"
    RESUME_VERSION ||--o{ JOB_APPLICATION : attached
    JOB_APPLICATION ||--|{ COMMUNICATION_LOG : "emails (master-detail)"
    JOB_APPLICATION ||--o{ INTERVIEW : has
    JOB_APPLICATION ||--o{ REFERRAL : supports
    JOB_APPLICATION ||--o{ INTEGRATION_LOG : logs
    EMAIL_TEMPLATE }o--o{ COMMUNICATION_LOG : renders

    JOB_OPENING {
        string Source
        string Location
        number Match_Score
        string Duplicate_Key
        string Status
    }
    JOB_APPLICATION {
        string Status
        date Applied_Date
        date Next_Follow_Up_Date
        boolean Outreach
    }
    COMMUNICATION_LOG {
        string Direction
        string Type
        string Status
        string Gmail_Thread_Id
        string Idempotency_Key
        boolean Test_Mode
    }
```

---

## 🎯 Match Score

```mermaid
pie showData
    title Maximum positive points
    "Salesforce skills" : 30
    "Location fit" : 15
    "Resume skills (3 each)" : 15
    "Experience fit" : 10
    "Fresher-friendly" : 10
```

| Signal | Points |
|---|:---:|
| Salesforce development skills (Apex, LWC, Salesforce) | **+30** |
| Location fit (India city / remote India) | up to **+15** |
| Experience fit | up to **+10** |
| Each resume skill found (Triggers, SOQL, Flows, Async Apex, REST …) | **+3** each, max +15 |
| Fresher-friendly wording | **+10** |
| Salesforce specialist areas you haven't used (CPQ, OmniStudio, MuleSoft …) | **−5** each, max −10 |
| Non-Salesforce tech (AWS, Azure, Python, .NET, React, DevOps …) | **−10** each, max −30 |

> Openings that score **70+** qualify for hiring manager outreach.

---

## 🛡️ Safety

There are two send paths and they are guarded differently. Test mode covers the first one only.

| Guardrail | How it works |
|---|---|
| 🧪 **Test mode** | Recruiter email (drafts, follow-ups, digest) goes to your own test address, never to a recruiter |
| ⚠️ **Outreach is separate** | Hiring manager outreach does **not** consult test mode. It needs *Automation Enabled*, *Outreach Enabled* and *Send To Real Hiring Managers*; with the third on, email reaches the manager |
| ✅ **Verified addresses only** | Outreach emails a manager only when you have ticked *Email Verified* on that record yourself. CSV import leaves it unticked, because it can check an address's format and nothing else |
| 🔑 **Idempotency** | One key = at most one send. Unclear results go to *Needs Review* and are never resent automatically |
| 📉 **Caps** | Daily send cap (20) and outreach daily limit (10) |
| 🔌 **Automation switch** | Every scheduled job re-checks *Automation Enabled* before it runs |
| 🔐 **Secrets** | OAuth tokens and the JSearch key live in named credentials, so Apex never sees them. Adzuna and Jooble keys sit in Encrypted Text on the JAMS Credential record, because their APIs require the key in the request URL — keep CALLOUT debug logging off |
| 🚫 **No scraping** | Official APIs only. Every job links back to its source |

---

## 🚀 Quick start

Needs Node 22 or newer and Salesforce CLI 2.162+. On older Node the CLI exits with
`TypeError: webidl.util.markAsUncloneable is not a function` before it reaches your org.

```bash
# 1. Clone and log in
git clone https://github.com/vipulraj3/JobPipeline.git
cd JobPipeline/jams
sf org login web -a jams-dev

# 2. Validate, then deploy
cd .. && chmod +x deploy.sh
./deploy.sh --dry-run          # runs all JAMS tests, changes nothing, exits non-zero on failure
./deploy.sh

# 3. Give yourself access
sf org assign permset -n JAMS_User -o jams-dev
```

Then:
1. Connect Gmail through the `Gmail_API` Named Credential.
2. Create the **JAMS Credential** record named `Default` and enter your Adzuna and Jooble keys
   (stored encrypted). For JSearch, add an `ApiKey` parameter to the **JAMS_JSearch** external
   credential instead — its key never enters Apex.
3. Upload your resume PDF and create your email templates.
4. Turn on automation.

The full guide is in [`docs/JAMS-PROJECT-REPORT.md`](jams/docs/JAMS-PROJECT-REPORT.md#10-setup-guide-for-a-new-salesforce-org).

---

## 🧰 Tech stack

| | |
|---|---|
| **Platform** | Salesforce Developer Edition, Lightning Experience |
| **Backend** | Apex (Queueable, Schedulable, triggers), SOQL in user mode |
| **Frontend** | Lightning Web Components, SLDS, custom SVG charts |
| **Integrations** | Gmail REST API (OAuth 2.0 via Named Credential), Remotive, Adzuna, Jooble, JSearch |
| **Tooling** | Salesforce CLI, VS Code, Git, bash deploy script with test gating |

---

## 📁 Repository structure

```
JobPipeline/
├── deploy.sh                      # dry run / deploy with JAMS test gating
├── .github/workflows/ci.yml       # lint, format, LWC tests, personal-address scan
└── jams/
    ├── force-app/main/default/
    │   ├── classes/               # 53 Apex classes + 47 test classes
    │   ├── lwc/                   # 12 Lightning Web Components (+ Jest tests)
    │   ├── objects/               # custom objects, settings and metadata
    │   ├── namedCredentials/      # Gmail_API, JAMS_JSearch
    │   ├── externalCredentials/   # JAMS_JSearch (holds the API key)
    │   ├── flexipages/ tabs/      # JAMS app pages
    │   ├── reports/ dashboards/   # 8 reports + JAMS Overview
    │   └── permissionsets/        # JAMS_User
    ├── scripts/apex/              # demo seed/check, e2e, security check, rescore
    └── docs/                      # architecture, runbook, ADRs, phase notes
```

---

## 📚 Documentation

| Doc | What's inside |
|---|---|
| [Project report](jams/docs/JAMS-PROJECT-REPORT.md) | Features, architecture, data model and a **full setup guide** |
| [Runbook](jams/docs/RUNBOOK.md) | Daily use, settings, outreach, deploys and troubleshooting |
| [Architecture](jams/docs/ARCHITECTURE.md) | Flows, safety model and code map |
| [Activation](jams/docs/ACTIVATION.md) | Switch-on checklist and off switch |
| [Decisions](jams/docs/adr/) | Architecture decision records |

---

## 🗺️ Build journey

```mermaid
timeline
    title 26 phases
    Foundation : Requirements : Data model : Security : Apex & triggers
    Experience : Dashboard : Explorer & Kanban : Email composer
    Gmail : OAuth : Sending with resume : Reply detection : Follow-ups
    Discovery : Remotive & Adzuna : Jooble & JSearch : Resume scoring
    Operations : Ops Center & retries : Reports : Security review : E2E tests
    Growth : Dashboard redesign : Hiring manager outreach : Salesforce-only scoring
```

---

<p align="center">
  Built by <b>Vipul Raj</b>, a Salesforce developer, as a hands-on Apex, LWC and integration project.<br/>
  <sub>Personal project. Not affiliated with Salesforce, Google or any job board.</sub>
</p>

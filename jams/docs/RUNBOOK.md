# JAMS Runbook

Everything you need to run the JAMS job pipeline day to day. Put this file at
`~/JobPipeline/jams/docs/RUNBOOK.md`.

- Org alias: `jams-dev`
- Project: `~/JobPipeline/jams`
- Deploy script: `~/JobPipeline/deploy.sh`
- GitHub: `github.com/vipulraj3/JobPipeline` (branch `main`)
- All times below are India time (Asia/Kolkata).

---

## 1. What runs automatically

| Time                                | Job                 | What it does                                                                                                                                    |
| ----------------------------------- | ------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| Daily 8:30 AM                       | JobFeedScheduler    | Fetches Salesforce openings from Remotive, Adzuna, Jooble and JSearch, scores them, then emails you a digest.                                   |
| Every 4 hours (12:15, 4:15, 8:15 …) | ReplyCheckScheduler | Checks Gmail for replies and suggests a category, such as interview or rejection.                                                               |
| Daily 9:10 AM                       | FollowUpScheduler   | Creates follow-up drafts for applications that are due.                                                                                         |
| Hourly at :45                       | RetryScheduler      | Retries feed or send steps that failed for temporary reasons. Stops after 3 tries.                                                              |
| Weekdays 10:30 AM                   | OutreachScheduler   | Emails hiring managers about matching openings, and follows up after 3 working days with no reply. Only runs after you schedule it (section 6). |

Each job checks the settings again when it runs. Turning automation off stops all of them (section 10).

---

## 2. Settings: where everything lives

| What                                                           | Where                                                                                                                                                                  |
| -------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Automation on/off, test mode, daily send cap, follow-up timing | `force-app/main/default/customMetadata/JAMS_Setting.Default.md-meta.xml`. Change the file, then deploy. A change made only in Setup is overwritten by the next deploy. |
| Test recipient (where trial and test emails go)                | Setup > Custom Settings > **JAMS Test Setting** > Manage                                                                                                               |
| Jooble and JSearch API keys                                    | Setup > Custom Settings > **Job Feed Key** > Manage (`Jooble_Key__c`, `JSearch_Key__c`)                                                                                |
| Adzuna keys (optional)                                         | Setup > Custom Settings > **Adzuna Credential** > Manage (App Id, App Key)                                                                                             |
| Hiring manager outreach                                        | Setup > Custom Settings > **Outreach Setting** > Manage (section 6)                                                                                                    |
| Gmail connection                                               | Named credential. Reconnect it from Setup about once a week while the Google app is in Testing.                                                                        |

**API keys stay only in the org's custom settings.** Never put them in git, chat or logs.

Where to get the keys:

- Jooble: jooble.org/api/about
- JSearch: OpenWeb Ninja (app.openwebninja.com). Use the JSearch API key, sent as `x-api-key`.
- Adzuna: developer.adzuna.com

---

## 3. One-time checklist

- [ ] Gmail connected. Ops Center > Check Gmail shows your address.
- [ ] Test recipient set in JAMS Test Setting.
- [ ] Jooble and JSearch keys saved. Adzuna keys are optional.
- [ ] One **Resume Version** marked default, with your current PDF (under 1 MB) in its Files.
- [ ] Active **Email Templates**: Initial Application, Follow-up 1, Follow-up 2.
- [ ] Setup > Deployment Settings > **"Allow deployments of components when corresponding Apex jobs are pending or in progress"** is ticked. Without it, deploys fail while jobs are scheduled.
- [ ] Setup > Schema Settings > **Restrict access to custom settings** is on.
- [ ] MFA is on for your Salesforce user and your Google account.

---

## 4. Daily routine (5 minutes)

1. **Dashboard:** new openings, top matches, follow-ups due, upcoming interviews.
2. **Openings:** shortlist good openings and create application drafts.
3. **Ops Center:** approve drafts you want sent, check "Emails to check" and any errors.
4. **Application page:** accept or dismiss reply suggestions and record interview outcomes.
5. **Outreach tab:** see what was sent to hiring managers today.

---

## 5. Email templates and placeholders

Templates live in the **Email Templates** tab. Write a message once and JAMS fills in the details:

| Placeholder                | Filled with                 |
| -------------------------- | --------------------------- |
| `{{Recruiter_First_Name}}` | Hiring manager's first name |
| `{{Company}}`              | Company name                |
| `{{Job_Title}}`            | Job opening title           |
| `{{Candidate_Name}}`       | Your name                   |

Use double curly braces and spell the placeholders exactly as shown. JAMS refuses to build an email whose template has an unknown placeholder.

Example:

```
Subject: Application for {{Job_Title}} at {{Company}}

Hi {{Recruiter_First_Name}},

I came across the {{Job_Title}} opening at {{Company}} and would love to be considered.
I'm a Salesforce developer with hands-on experience in Apex, LWC, Flows and integrations.
My resume is attached.

Thanks,
{{Candidate_Name}}
```

To change one email before it is sent, open its **Communication Log** record and edit Subject and Body.

---

## 6. Hiring manager outreach

### How it decides who to email

A manager gets an email only when all of these are true:

- JAMS has an opening at **the same company**. "Pvt Ltd", "India" and similar suffixes are ignored.
- The opening was found in the **last 14 days** and scores at least **Minimum Match Score** (70).
- The opening is Verification Pending, Open or Shortlisted, and you haven't applied to it yet.
- The manager hasn't opted out and hasn't been emailed by outreach in the last 30 days.

Each run sends at most one email per company. Your default resume PDF is attached. If there's no reply after **3 working days**, it sends one follow-up in the same thread, and that's the last email.

### Outreach Setting fields

| Field                        | Trial                                         | Live                                  |
| ---------------------------- | --------------------------------------------- | ------------------------------------- |
| Outreach Enabled             | ticked                                        | ticked                                |
| Send To Real Hiring Managers | **unticked**: emails go to the test recipient | **ticked**: emails go to the managers |
| Daily Limit                  | 3                                             | 10 (max 20)                           |
| Follow-up After Working Days | 3                                             | 3                                     |
| Minimum Match Score          | 70                                            | 70                                    |

### CSV format

The first line must be the header. Save it as **real CSV**. In Numbers, use File > Export To > CSV, and delete the table title row first.

```
Name,Email,Company
Priya Sharma,priya@company.com,Infosys
```

Import it on the **Outreach** tab. If the upload doesn't work, import from Terminal:

```bash
cd ~/JobPipeline/jams && sf apex run -o jams-dev <<'EOF'
String csv = 'Name,Email,Company\nPriya Sharma,priya@company.com,Infosys';
System.debug('DIAG import: ' + RecruiterCsvImporter.importCsv(csv).message);
EOF
```

### Going live

1. Run a trial: Outreach tab > Run now. Check the emails in the test inbox.
2. Remove the trial data: `sf apex run -o jams-dev -f scripts/apex/jams-outreach-trial-cleanup.apex`
3. Import your real hiring managers.
4. Outreach Setting: tick **Send To Real Hiring Managers** and set Daily Limit to 10.
5. Outreach tab: click **Schedule weekdays 10:30**.

### Check why nothing was sent

```bash
cd ~/JobPipeline/jams && sf apex run -o jams-dev <<'EOF'
System.debug('DIAG run: ' + OutreachPlanner.run().message);
for (AggregateResult a : [SELECT Company__r.Name c, MAX(Match_Score__c) m FROM Job_Opening__c WHERE Match_Score__c >= 70 AND Date_Discovered__c = LAST_N_DAYS:14 AND Status__c IN ('Verification Pending','Open','Shortlisted') GROUP BY Company__r.Name LIMIT 20]) System.debug('DIAG opening: ' + a.get('c') + ' score ' + a.get('m'));
for (Recruiter__c r : [SELECT Email__c, Company__r.Name, Email_Verified__c FROM Recruiter__c ORDER BY CreatedDate DESC LIMIT 20]) System.debug('DIAG manager: ' + r.Company__r.Name + ' | ' + r.Email__c + ' | verified ' + r.Email_Verified__c);
EOF
```

Note: the first line runs outreach for real, so it can queue emails.

---

## 7. How the Match Score works (0 to 100)

- Salesforce skills in the posting (Apex, LWC, Salesforce): +30
- Location and experience fit: up to +15 and +10
- Skills from your resume (Triggers, SOQL, Flows, Async Apex, …): +3 each, up to +15
- Fresher-friendly wording (fresher, trainee, 0 to 2 years): +10
- Salesforce specialist areas you haven't used (CPQ, OmniStudio, Marketing Cloud, MuleSoft, …): −5 each, down to −10
- **Non-Salesforce tech (AWS, Azure, Python, .NET, Java backend, React/Angular, DevOps, SAP/ServiceNow, …): −10 each, down to −30**

To change your profile, edit the lists in `ResumeProfile.cls`. Existing openings keep their old score until you rescore them:

```bash
cd ~/JobPipeline/jams && sf apex run -o jams-dev -f scripts/apex/jams-rescore-openings.apex | grep RESCORE
```

---

## 8. Deploying a change

```bash
cd ~/JobPipeline/jams && unzip -o ~/Downloads/<zip-name>.zip
cd ~/JobPipeline && ./deploy.sh --dry-run        # must show: Succeeded, failures: 0
./deploy.sh                                       # real deploy, only after the dry run passes
git add -A && git commit -m "<what changed>" && git push
```

- `permission denied: ./deploy.sh` → `chmod +x deploy.sh`
- A dry run that fails with 0 test failures is usually code coverage. See the details with:
  `sf project deploy report --use-most-recent -o jams-dev --json` and read `codeCoverageWarnings`.
- If a file is read-only when a patch script runs: `chmod u+w <file>`.

---

## 9. Scheduling commands

Each line is safe to repeat. It prints "Already scheduled." if the job is already scheduled.

```bash
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+JobFeedScheduler.scheduleDaily());"            | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+ReplyCheckScheduler.scheduleEveryFourHours());" | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+FollowUpScheduler.scheduleDaily());"            | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+RetryScheduler.scheduleHourly());"              | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+OutreachScheduler.scheduleWeekdays());"         | sf apex run -o jams-dev | grep JAMSACT
```

---

## 10. Off switch

```bash
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+JobFeedScheduler.unschedule()+' / '+ReplyCheckScheduler.unschedule()+' / '+FollowUpScheduler.unschedule()+' / '+RetryScheduler.unschedule()+' / '+OutreachScheduler.unschedule());" | sf apex run -o jams-dev | grep JAMSACT
```

To stop only outreach, untick **Outreach Enabled** in Outreach Setting. To stop everything for good, set `Automation_Enabled__c` to `false` in the JAMS Setting file and deploy.

---

## 11. Troubleshooting

| Problem                                             | Fix                                                                                                                                                      |
| --------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Gmail sends fail with 401 / "reconnect"             | The Google token expired. Reconnect Gmail, then click Check Gmail in Ops Center.                                                                         |
| Email shows **Needs Review**                        | The send result is unknown. Look in Gmail Sent. If it's there, mark it Sent. If not, mark it Failed and make a new draft. Never resend before you check. |
| Email shows **Failed**                              | Read its error, fix the cause (template, resume or recipient), then make a new draft.                                                                    |
| "Resume problem" / "no file"                        | The default Resume Version needs a PDF under 1 MB in its Files.                                                                                          |
| "Daily send cap reached"                            | Wait 24 hours, or raise Daily Send Cap in the JAMS Setting.                                                                                              |
| Outreach: "0 new emails queued"                     | No manager's company matches an opening scoring 70+ from the last 14 days. Run the check in section 6.                                                   |
| CSV import adds nothing                             | The file isn't real CSV, or the first line isn't the header. Export again as CSV.                                                                        |
| A feed shows no new jobs, and a retest does nothing | Each feed runs once per 20 hours. To retest, delete the latest "<Feed> fetch:" Integration Log first, then run it in a separate command.                 |
| JSearch 403                                         | The key or plan is wrong. Check the key on OpenWeb Ninja and update Job Feed Key.                                                                        |
| Deploy: "schedulable class has jobs pending"        | Tick the Deployment Settings checkbox (section 3).                                                                                                       |
| A test fails because a job is already scheduled     | Scheduler tests must call `X.unschedule()` first. Real jobs in the org are visible to tests.                                                             |

Health checks you can run any time:

```bash
sf apex run --file scripts/apex/jams-security-check.apex -o jams-dev | grep JAMSSEC
```

---

## 12. Ground rules

- No deploy and no live email automation without your explicit approval.
- Tokens, secrets and API keys are never invented, logged or committed.
- Test emails go only to your own test addresses.
- Job feeds credit their source and link back. No scraping of Naukri, LinkedIn or Indeed, only official APIs.
- Only remote jobs open to India and jobs in India count. International onsite jobs are not accepted.
- Before making the GitHub repo public, remove personal test email addresses from `scripts/apex/`.

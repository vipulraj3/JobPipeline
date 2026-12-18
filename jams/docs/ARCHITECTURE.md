# Architecture

## Data model

| Object                      | Purpose                                                                                    | Key links                                   |
| --------------------------- | ------------------------------------------------------------------------------------------ | ------------------------------------------- |
| Company__c                  | Employer                                                                                   |                                             |
| Recruiter__c                | Contact at a company; email, verified flag, source, opt-out                                | Company                                     |
| Job_Opening__c              | A discovered job; source, location, experience, match score, duplicate key, status         | Company, Recruiter                          |
| Job_Application__c          | Your application; status, channel, applied date, follow-up dates and count                 | Opening, Company, Recruiter, Resume Version |
| Communication_Log__c        | Every email: drafts, sends, replies; status, Gmail ids, idempotency key, suggestion fields | Application (master-detail)                 |
| Email_Template__c           | Subject/body templates with `{{placeholders}}` per type                                    |                                             |
| Resume_Version__c           | Resume record; the newest PDF in its Files is attached to sends                            |                                             |
| Interview__c                | Rounds with status, result, notes                                                          | Application                                 |
| Referral__c                 | Referral requests and their status                                                         | Company, Opening, Application               |
| Integration_Log__c          | Warnings/errors from integrations, retry count and next retry time                         | Application                                 |
| JAMS_Setting__mdt (Default) | Automation on/off, test mode, send cap, follow-up timing, preferred companies              |                                             |
| JAMS_Test_Setting__c        | Test recipient address                                                                     |                                             |
| Adzuna_Credential__c        | Adzuna app id/key (hierarchy custom setting; not in JAMS_User)                             |                                             |

## Main flows

1. **Find jobs:** Remotive and Adzuna feeds and CSV import create openings. The opening trigger
   builds a duplicate key and a match score (JobScorer, preferred companies). A digest of the best
   new matches goes to your own mailbox.
2. **Apply:** shortlisted openings become application drafts. The composer renders a template for
   the application; `EmailDraftService` saves it as a Draft log (one live email per type).
3. **Send (test mode):** approving a draft (Ops Center) or a composer test send queues
   `GmailSender.SendJob`. It builds the MIME message, attaches the resume PDF, calls Gmail once
   through the `Gmail_API` named credential and records Sent / Failed / Needs Review.
4. **Replies:** `ReplyDetector` reads the Gmail threads of sent emails (headers only) and saves
   new inbound messages once. Real replies move the application to Replied; test replies don't.
   The rule-based `ReplyClassifier` suggests a category on each inbound message.
5. **Lifecycle and follow-ups:** `ApplicationLifecycle` sets follow-up dates when an application
   is Applied and clears them on Replied/Interview/Offer/Rejected/Withdrawn/Closed.
   `FollowUpPlanner` makes Follow-up 1/2 drafts when due. It never sends.
6. **Interviews and referrals:** saving a live interview moves a submitted application to
   Interview. Panel, timeline and referral board read and update these records only.
7. **Monitoring:** integration problems go to Integration_Log__c. Read-only jobs that fail get a
   retry schedule (15 min, 1 h, 4 h); `RetryService` runs due retries. The Ops Center shows it all.

## Safety model

- Test mode gate in every send path; the recipient is always the test address or your mailbox.
- One idempotency key = at most one send. Unclear results become Needs Review, never auto-resent.
- Daily send cap (default 20).
- Automation off by default; every job re-checks it when it runs.
- Apex is `with sharing` and uses user mode; secrets never logged.

## Code map (main classes)

Feeds: `RemotiveFeed`, `AdzunaFeed`, `JobDigest`, `JobFeedJob`, `JobFeedScheduler`, `JobCsvImporter`.
Scoring and keys: `JobScorer`, `DuplicateKeyBuilder`, `JobOpeningTriggerHandler`.
Applications: `JobApplicationTriggerHandler`, `ApplicationLifecycle`, `BusinessDayCalculator`,
`ApplicationDraftController`, `PipelineController`, `DashboardController`, `OpeningExplorerController`.
Email: `TemplateRenderer`, `EmailComposer`, `EmailDraftService`, `MimeMessageBuilder`,
`ResumeFileService`, `GmailConnection`, `GmailSender`, `GmailThreadReader`, `ReplyDetector`,
`ReplyCheckJob`, `ReplyCheckScheduler`, `FollowUpPlanner`, `FollowUpScheduler`.
Interviews/referrals: `InterviewTriggerHandler`, `InterviewPanelController`,
`InterviewTimelineController`, `ReferralBoardController`.
Suggestions: `ReplyClassifier`, `CommunicationLogSuggester`, `ReplySuggestionController`.
Ops: `OpsCenterController`, `RetryService`, `RetryScheduler`. Settings: `JamsSettings`.

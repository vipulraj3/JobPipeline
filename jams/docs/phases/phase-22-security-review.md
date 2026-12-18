# Phase 22: Security review

**Scope:** permissions, secrets, logging, data and sending safety for JAMS in `jams-dev`.
**How:** a code review of every JAMS class, trigger, LWC and permission file, plus the read-only
org check in `scripts/apex/jams-security-check.apex` (run it after any change).

## Summary

No blocking issues found. JAMS cannot email a recruiter today: every send path refuses unless
test mode is on, and in test mode the recipient is always the test address. Remaining items are
hardening steps for go-live, listed under _Actions_.

## What was checked

| Area              | Result                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| ----------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Sharing           | Every Apex class is `with sharing`. No `without sharing`.                                                                                                                                                                                                                                                                                                                                                                                                                                |
| CRUD / FLS        | Controllers and services query and save `WITH USER_MODE` / `AccessLevel.USER_MODE`. Two trigger handlers (`JobApplicationTriggerHandler`, `JobOpeningTriggerHandler`) read the parent Job Opening / Company in system mode to fill fields; read-only lookups, acceptable.                                                                                                                                                                                                                |
| SOQL injection    | One dynamic query (`OpeningExplorerController`) uses `Database.queryWithBinds` with user input only in binds and LIKE input escaped. No `Database.query` with concatenated input.                                                                                                                                                                                                                                                                                                        |
| XSS               | LWCs use template binding only. No `innerHTML` or `lwc:dom="manual"`.                                                                                                                                                                                                                                                                                                                                                                                                                    |
| Secrets: Gmail    | OAuth tokens live in the Named Credential `Gmail_API`; Apex never reads or logs them.                                                                                                                                                                                                                                                                                                                                                                                                    |
| Secrets: Adzuna   | App ID and key are in the hierarchy custom setting `Adzuna_Credential__c`. The JAMS_User permission set grants no access to it; Apex reads it with `getOrgDefaults()`. The key travels in the request URL (Adzuna's API design), and failures log only the HTTP status or error type, never the URL.                                                                                                                                                                                     |
| Logging           | Integration logs store short messages (250 chars), error types and HTTP codes. No email bodies, no tokens, no keys. No `System.debug` in non-test code.                                                                                                                                                                                                                                                                                                                                  |
| Sending safety    | `GmailSender` refuses when test mode is off; the recipient is the JAMS Test Setting address or the connected mailbox; one idempotency key = one send; daily cap; unclear results become _Needs Review_ and are never re-sent automatically. The Ops Center approval path reuses the same sender and checks. Retries cover only read-only jobs (feeds, reply check), never sends or the digest. The daily digest goes only to the connected mailbox itself (read from its Gmail profile). |
| Reply suggestions | Rule-based, no external AI call; nothing changes unless the user accepts. Test-mode replies never change application status.                                                                                                                                                                                                                                                                                                                                                             |
| Remote sites      | Only `https://api.adzuna.com` and `https://remotive.com`, both HTTPS. Gmail goes through the Named Credential.                                                                                                                                                                                                                                                                                                                                                                           |
| Permissions       | One permission set, `JAMS_User`, with full CRUD and View/Modify All on JAMS objects. Fine for a single-user org; narrow it before adding other users.                                                                                                                                                                                                                                                                                                                                    |
| Personal data     | Recruiter names and emails, your resume PDF and email text are stored in the org. Demo data uses `example.com` and is removed by `jams-demo-cleanup.apex`.                                                                                                                                                                                                                                                                                                                               |

## Actions

Before go-live (Phase 23 checklist):

1. **Restrict custom settings:** Setup → Schema Settings → turn on _Restrict access to custom settings_, so only admins can read `Adzuna_Credential__c` through the API.
2. **MFA:** keep multi-factor sign-in on for the Salesforce user and the Google account used by Gmail.
3. **Google OAuth app:** the app is in Testing mode, so the token expires about every 7 days. Before live use, either accept weekly reconnects or publish the app (Google verification is needed for Gmail scopes). Keep scopes to send and read-only.
4. **Repo hygiene:** run `git grep -nIiE "app_key|client_secret|refresh_token|Bearer " -- force-app scripts docs` before every push; it should return nothing.
5. **Log retention:** integration logs are kept forever today. Delete old ones by hand from the Integration Log list view, or add a purge job later.
6. **Live sending:** turning test mode off is a separate decision with its own review. The current sender refuses non-test sends, so live sending needs a code change, not just a setting.
7. **Test recipient:** it's currently set to the address used for the end-to-end test. Change or clear it in Setup → Custom Settings → JAMS Test Setting when that test mailbox should stop getting test emails.

Optional later: split `JAMS_User` into a read-only and an editor permission set if anyone else gets access.

## Re-checking

```bash
sf apex run --file scripts/apex/jams-security-check.apex -o jams-dev | grep JAMSSEC
```

Expect PASS on the settings, logs and code lines. WARN lines need a look; INFO lines are for the record.

## Org check results (2026-12-17)

- PASS: test mode on, automation off, send cap 20, no secrets in any log, no `System.debug`, no string-built SOQL.
- Access: only one user has JAMS_User. The org has 6 active standard users, the others from other apps in this org.
- WARN, Named Credential endpoint `null`: `Gmail_API` is a newer-style named credential whose URL isn't exposed to SOQL. Gmail calls work (end-to-end test passed), so this is a reporting gap, not a problem.
- WARN, `ParticipantTriggerHandler` and `ExpenseItemTriggerHandler` are `without sharing`: these are not JAMS classes and touch no JAMS data. They're out of scope here; review them separately if that other app matters.

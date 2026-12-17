# Activation checklist

JAMS is fully built and tested in test mode. Work through this list in order. Each step is
reversible; the "Off switch" section undoes everything.

## 1. Before switching anything on

- [ ] All tests pass: `~/JobPipeline/deploy.sh --dry-run` shows 0 failures.
- [ ] Demo data removed: run `jams-demo-cleanup.apex`.
- [ ] Setup → Schema Settings → **Restrict access to custom settings** is on.
- [ ] MFA on for the Salesforce user and the Google account.
- [ ] Gmail connected (Ops Center → Check Gmail shows your address).
- [ ] Test recipient is the address you want test emails to go to
      (Setup → Custom Settings → JAMS Test Setting).
- [ ] Active email templates exist for Initial Application, Follow-up 1 and Follow-up 2.
- [ ] One Resume Version marked default, with your current PDF (under 1 MB) in its Files.
- [ ] Adzuna keys set (optional; the feed skips politely without them).
- [ ] Security check has no new WARN lines.

## 2. Turn on automation

- [ ] In `JAMS_Setting.Default.md-meta.xml` set `Automation_Enabled__c` to `true`. Keep
      `Test_Mode__c` `true`. Dry run, then deploy.

## 3. Schedule the jobs

Run in the terminal (each line is safe to repeat; it says "Already scheduled."):

```bash
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+JobFeedScheduler.scheduleDaily());"            | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+ReplyCheckScheduler.scheduleEveryFourHours());" | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+FollowUpScheduler.scheduleDaily());"            | sf apex run -o jams-dev | grep JAMSACT
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+RetryScheduler.scheduleHourly());"              | sf apex run -o jams-dev | grep JAMSACT
```

- [ ] Ops Center shows all 4 jobs scheduled with a next run time.

## 4. Watch the first days

- [ ] Day 1: digest arrives in your own mailbox; Ops Center has no errors.
- [ ] Follow-up drafts appear for due applications (drafts only; you approve).
- [ ] Reply check picks up test replies.

## 5. Live sending (separate decision)

Sending to real recruiters is **not** enabled by any setting. `GmailSender` refuses non-test
sends by design, so going live needs a reviewed code change, its own tests and your explicit
go-ahead. Until then, approving a draft sends only to the test recipient.

## Off switch

```bash
echo "System.debug(LoggingLevel.ERROR,'JAMSACT '+JobFeedScheduler.unschedule()+' / '+ReplyCheckScheduler.unschedule()+' / '+FollowUpScheduler.unschedule()+' / '+RetryScheduler.unschedule());" | sf apex run -o jams-dev | grep JAMSACT
```

Then set `Automation_Enabled__c` back to `false` and deploy. Every job also re-checks the
setting when it runs, so switching it off stops queued work.

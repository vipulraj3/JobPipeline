# Operations and troubleshooting

## Daily use

1. Dashboard: check follow-ups due and new replies.
2. Opening Explorer: shortlist good openings, create application drafts.
3. Ops Center: review drafts, approve the ones to send, check "Emails to check" and problems.
4. Application page: read reply suggestions, accept or dismiss; record interview outcomes.

## Common situations

| Situation                                               | What to do                                                                                                                                                               |
| ------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Gmail says reconnect / sends fail with 401              | The Google token expired (about every 7 days while the Google app is in Testing). Reconnect Gmail, then use Check Gmail in the Ops Center.                               |
| An email shows **Needs Review**                         | The send result is unknown. Look in the Gmail Sent folder. Found it: **mark Sent**. Not there: **mark Failed**, then make a new draft. Never send again before checking. |
| An email shows **Failed**                               | Read its error. Fix the cause (template, resume, recipient), then save a new draft.                                                                                      |
| "Resume problem"                                        | The application's Resume Version has no PDF, or it isn't a PDF, or it's over 1 MB. Upload a smaller PDF to that record's Files list.                                     |
| "Daily send cap reached"                                | Wait 24 hours or raise Daily Send Cap in the JAMS Setting (keep it low).                                                                                                 |
| Feed errors with "Retry n queued"                       | Nothing to do; the retry runner will try again (when automation and the retry job are on). After 3 retries it stops.                                                     |
| Draft not created: "already Approved/Sent/Needs Review" | One live email per type per application. Resolve the existing one first.                                                                                                 |
| Follow-up drafts not appearing                          | Application must be Applied or Follow-up Due, have Automated Follow Up Enabled, a verified recruiter email and an active Follow-up template.                             |

## Checks you can run any time

```bash
sf apex run --file scripts/apex/jams-security-check.apex -o jams-dev | grep JAMSSEC
sf apex run --file scripts/apex/jams-demo-seed.apex  -o jams-dev | grep JAMSDEMO
sf apex run --file scripts/apex/jams-demo-check.apex -o jams-dev | grep JAMSCHECK
sf apex run --file scripts/apex/jams-demo-cleanup.apex -o jams-dev | grep JAMSDEMO
```

## Changing settings

The JAMS Setting **Default** record is in the repo at
`force-app/main/default/customMetadata/JAMS_Setting.Default.md-meta.xml`. Change it there and
deploy. If you change it in Setup instead, the next deploy puts the file's values back.

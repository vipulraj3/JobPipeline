# Phase 17: Interviews and referrals

**Status:** Done, deployed to `jams-dev`. Apex tests after this phase: 246, 0 failures.
**Safety:** Nothing in this phase sends an email, calls out, or contacts anyone. Every Apex class runs `with sharing` and uses user mode for queries and DML.

## What it adds

| Step | What                                                                                | Main files                                                                                               |
| ---- | ----------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| 1    | Interview and Referral objects, tabs, permissions                                   | `objects/Interview__c`, `objects/Referral__c`                                                            |
| 2    | Interview trigger that moves an application to Interview, plus the panel controller | `InterviewTrigger`, `InterviewTriggerHandler`, `InterviewPanelController`                                |
| 3    | Interview Panel page                                                                | `lwc/jamsInterviewPanel`, `flexipages/JAMS_Interviews`, tab `JAMS_Interviews`                            |
| 4    | Referral Board (Kanban)                                                             | `lwc/jamsReferralBoard`, `ReferralBoardController`, `flexipages/JAMS_Referrals`, tab `JAMS_Referrals`    |
| 5    | Interview timeline on the Job Application page                                      | `lwc/jamsInterviewTimeline`, `InterviewTimelineController`, `Job_Application_Record_Page` (Activity tab) |

## Data model

### Interview__c

| Field                           | Type                    | Notes                                                                      |
| ------------------------------- | ----------------------- | -------------------------------------------------------------------------- |
| Job_Application__c              | Lookup, Restrict delete | An application with interviews can't be deleted                            |
| Round__c                        | Picklist                | Screening, Technical 1, Technical 2, Managerial, HR, Other                 |
| Mode__c                         | Picklist                | Phone, Video, Onsite                                                       |
| Status__c                       | Picklist                | Scheduled, Completed, Cancelled, Rescheduled                               |
| Result__c                       | Picklist                | Pending, Positive, Negative                                                |
| Scheduled_At__c                 | Date/Time               | Required when Status is Scheduled (validation rule `Scheduled_Needs_Date`) |
| Interviewer_Name__c             | Text                    |                                                                            |
| Prep_Notes__c, Outcome_Notes__c | Long text               |                                                                            |

### Referral__c

The Name field is labelled **Referrer Name**.

| Field                              | Type                       | Notes                                           |
| ---------------------------------- | -------------------------- | ----------------------------------------------- |
| Company__c                         | Lookup, Restrict delete    |                                                 |
| Job_Opening__c, Job_Application__c | Lookup, Set null on delete | Both optional                                   |
| Relationship__c                    | Picklist                   | Friend, Alumni, Colleague, Other                |
| Status__c                          | Picklist                   | Asked, Agreed, Submitted, No response, Declined |
| Date_Asked__c                      | Date                       |                                                 |
| Notes__c                           | Long text                  |                                                 |

## Automation: InterviewTrigger

After insert or update, when an interview is Scheduled, Rescheduled or Completed (and its status or application changed), the linked application moves to **Interview**, but only if it is currently Applied, Follow-up Due or Replied.

- Draft and Approved applications are left alone, because Interview needs an applied date.
- Offer, Rejected, Withdrawn and Closed are never moved backwards.
- Moving to Interview stops follow-ups through the existing ApplicationLifecycle logic.
- Bulk-safe: one query and one partial-success update per batch.

## Screens

**Interview Panel** (tab _Interview Panel_)

- Tiles: interviews in the next 7 days, interviews past their time still Scheduled (awaiting outcome), open referrals (Asked, Agreed, Submitted), and applications at Offer.
- Cards for upcoming Scheduled interviews, earliest first, plus a count per round (Cancelled excluded).

**Referral Board** (tab _Referral Board_)

- One column per referral status. Drag a card or use its menu to move it.
- `moveCard` rejects unknown statuses and only changes `Status__c`.

**Interview timeline** (Job Application page, Activity tab)

- The application's rounds in date order, with a progress bar ("1 of 3 rounds done").
- Dots: blue scheduled, green completed, amber needs outcome (Scheduled or Rescheduled and past its time), grey cancelled.
- **Record outcome** sets Result to Positive or Negative, saves notes (up to 5,000 characters) and marks the interview Completed. Cancelled interviews can't get an outcome.
- **Add** opens a new interview with the application filled in.

## Tests

| Class                               | Covers                                                                    |
| ----------------------------------- | ------------------------------------------------------------------------- |
| InterviewTriggerHandlerTest         | Promotion rules, no backwards moves, bulk insert                          |
| InterviewPanelControllerTest        | Upcoming list, summary counts                                             |
| ReferralBoardControllerTest (6)     | Board load, valid and invalid moves                                       |
| InterviewTimelineControllerTest (8) | Ordering, progress, needs-outcome flag, record outcome and its validation |

All four test classes are listed in `deploy.sh`.

## Manual checks in Brave

1. Interview Panel opens with tiles at 0 and an empty message.
2. Referral Board: a dummy referral can be created and dragged between columns.
3. Application page: Add creates a round on the timeline, and Record outcome turns it green.

Use dummy names only. Don't enter real people's details in the dev org.

## Permissions

`JAMS_User` gets object and field access for both objects, the two new tabs, and class access to the three controllers.

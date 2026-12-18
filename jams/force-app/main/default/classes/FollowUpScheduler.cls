/**
 * The daily timer for the follow-up planner. Deploying this code does not schedule anything:
 * scheduling is a separate step that only the user takes (scheduleDaily), and it can be removed with
 * unschedule. Each time it fires it does nothing while the setting "Automation Enabled" is off.
 *
 * It only prepares DRAFTS (through FollowUpPlanner). It never sends and never approves.
 * The planner makes no Gmail calls, so the timer can run it directly.
 */
public with sharing class FollowUpScheduler implements Schedulable {
    public static final String JOB_NAME = 'JAMS follow-up planner';
    // Every day at 09:10, in the time zone of the user who schedules it.
    public static final String CRON = '0 10 9 * * ?';

    @TestVisible
    private static FollowUpPlanner.Summary lastSummary;
    @TestVisible
    private static Boolean forceFailure = false;

    public void execute(SchedulableContext context) {
        if (!JamsSettings.automationEnabled()) {
            return;
        }
        try {
            if (forceFailure) {
                throw new IllegalArgumentException('simulated failure');
            }
            lastSummary = FollowUpPlanner.run();
            if (lastSummary.draftsCreated + lastSummary.draftsRefreshed > 0 || lastSummary.problems > 0) {
                write(
                    'Info',
                    'Follow-up check: ' +
                        lastSummary.draftsCreated +
                        ' draft(s) created, ' +
                        lastSummary.draftsRefreshed +
                        ' refreshed, ' +
                        lastSummary.skipped +
                        ' skipped, ' +
                        lastSummary.problems +
                        ' problem(s).'
                );
            }
        } catch (Exception e) {
            write('Error', 'Follow-up job failed: ' + e.getTypeName());
        }
    }

    private static void write(String level, String message) {
        Database.insert(
            new Integration_Log__c(
                Source__c = 'Follow-up Job',
                Level__c = level,
                Message__c = message.left(250)
            ),
            false,
            AccessLevel.USER_MODE
        );
    }

    // Run once, by hand, when you decide to start the daily follow-up drafts.
    public static String scheduleDaily() {
        if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME] > 0) {
            return 'Already scheduled.';
        }
        System.schedule(JOB_NAME, CRON, new FollowUpScheduler());
        return 'Scheduled. It only does anything while Automation Enabled is on.';
    }

    // Removes the schedule completely.
    public static String unschedule() {
        List<CronTrigger> existing = [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME];
        for (CronTrigger entry : existing) {
            System.abortJob(entry.Id);
        }
        return existing.size() + ' schedule(s) removed.';
    }
}

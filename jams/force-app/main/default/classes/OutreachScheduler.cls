/**
 * Runs hiring manager outreach on weekdays at 10:30 (org time zone, Asia/Kolkata). Does nothing
 * unless Automation Enabled and Outreach Enabled are both on. Scheduling is opt-in.
 */
public with sharing class OutreachScheduler implements Schedulable {
    public static final String JOB_NAME = 'JAMS hiring manager outreach';
    public static final String CRON = '0 30 10 ? * MON-FRI';

    @TestVisible
    private static String lastMessage;

    public void execute(SchedulableContext context) {
        if (!JamsSettings.automationEnabled() || !OutreachConfig.enabled()) {
            return;
        }
        try {
            lastMessage = OutreachPlanner.run().message;
        } catch (Exception e) {
            Database.insert(
                new Integration_Log__c(
                    Source__c = 'Gmail Send',
                    Level__c = 'Error',
                    Message__c = ('Outreach run failed: ' +
                        e.getTypeName() +
                        ': ' +
                        e.getMessage() +
                        ' (line ' +
                        e.getLineNumber() +
                        ')')
                        .left(250)
                ),
                false,
                AccessLevel.USER_MODE
            );
        }
    }

    public static Boolean isScheduled() {
        return [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME] > 0;
    }

    public static String scheduleWeekdays() {
        if (isScheduled()) {
            return 'Already scheduled.';
        }
        System.schedule(JOB_NAME, CRON, new OutreachScheduler());
        return 'Scheduled weekdays at 10:30. It only does anything while Automation and Outreach are enabled.';
    }

    public static String unschedule() {
        Integer removed = 0;
        for (CronTrigger t : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME]) {
            System.abortJob(t.Id);
            removed++;
        }
        return removed + ' schedule(s) removed.';
    }
}

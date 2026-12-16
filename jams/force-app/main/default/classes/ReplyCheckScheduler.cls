/**
 * The timer for the reply check. Deploying this code does not schedule anything: scheduling is a
 * separate step that only the user takes (scheduleEveryFourHours), and it can be removed with
 * unschedule. Each time it fires it does nothing while the setting "Automation Enabled" is off.
 *
 * It only hands off to ReplyCheckJob, because a scheduled job may not make Gmail calls itself.
 */
public with sharing class ReplyCheckScheduler implements Schedulable {

    public static final String JOB_NAME = 'JAMS reply check';
    // At 15 minutes past 00:00, 04:00, 08:00, 12:00, 16:00 and 20:00.
    public static final String CRON = '0 15 0,4,8,12,16,20 * * ?';

    public void execute(SchedulableContext context) {
        if (!JamsSettings.automationEnabled()) {
            return;
        }
        System.enqueueJob(new ReplyCheckJob());
    }

    // Run once, by hand, when you decide to start the automatic checks.
    public static String scheduleEveryFourHours() {
        if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME] > 0) {
            return 'Already scheduled.';
        }
        System.schedule(JOB_NAME, CRON, new ReplyCheckScheduler());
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

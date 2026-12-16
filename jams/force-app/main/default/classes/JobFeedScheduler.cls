/**
 * The daily timer for the job search. Deploying this code does not schedule anything: scheduling is a
 * separate step that only you take (scheduleDaily), and unschedule removes it completely.
 * Each time it fires it does nothing while the setting "Automation Enabled" is off. When it is on, it
 * starts the chain: Remotive, then Adzuna, then the digest to your own mailbox.
 */
public with sharing class JobFeedScheduler implements Schedulable {

    public static final String JOB_NAME = 'JAMS daily job search';
    // Every day at 08:30, in the time zone of the user who schedules it.
    public static final String CRON = '0 30 8 * * ?';

    public void execute(SchedulableContext context) {
        if (!JamsSettings.automationEnabled()) {
            return;
        }
        System.enqueueJob(new JobFeedJob('remotive'));
    }

    // Run once, by hand, when you decide to start the daily job search.
    public static String scheduleDaily() {
        if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME] > 0) {
            return 'Already scheduled.';
        }
        System.schedule(JOB_NAME, CRON, new JobFeedScheduler());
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

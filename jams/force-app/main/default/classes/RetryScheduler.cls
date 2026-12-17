/**
 * Runs RetryService.runDue() every hour at :45. Not scheduled by default: it is switched on from
 * the activation checklist. RetryService itself does nothing while Automation Enabled is off.
 */
public with sharing class RetryScheduler implements Schedulable {

    public static final String JOB_NAME = 'JAMS retry runner';
    public static final String CRON = '0 45 * * * ?';

    public void execute(SchedulableContext context) {
        RetryService.runDue();
    }

    public static String scheduleHourly() {
        if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME] > 0) {
            return 'Already scheduled.';
        }
        System.schedule(JOB_NAME, CRON, new RetryScheduler());
        return 'Scheduled hourly at :45.';
    }

    public static String unschedule() {
        List<CronTrigger> existing = [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME];
        for (CronTrigger scheduled : existing) {
            System.abortJob(scheduled.Id);
        }
        return existing.isEmpty() ? 'Not scheduled.' : 'Unscheduled.';
    }
}

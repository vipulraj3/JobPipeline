/**
 * Does one reply check in the background. It does nothing at all unless the setting
 * "Automation Enabled" is on, and it is checked again here, so switching automation off stops a
 * run that was already queued.
 *
 * Started only by ReplyCheckScheduler. A failure is written to the Integration Log
 * (error type only, never message text) and never thrown.
 */
public with sharing class ReplyCheckJob implements Queueable, Database.AllowsCallouts {
    @TestVisible
    private static ReplyDetector.Summary lastSummary;
    @TestVisible
    private static Boolean forceFailure = false;

    // 0 for a scheduled run, 1 or more for a retry.
    private final Integer attempt;

    public ReplyCheckJob() {
        this(0);
    }

    public ReplyCheckJob(Integer attempt) {
        this.attempt = attempt == null ? 0 : attempt;
    }
    public void execute(QueueableContext context) {
        if (!JamsSettings.automationEnabled()) {
            return;
        }
        try {
            if (forceFailure) {
                throw new IllegalArgumentException('simulated failure');
            }
            lastSummary = ReplyDetector.run();
        } catch (Exception e) {
            Database.insert(
                RetryService.failureLog(
                    'Gmail Sync',
                    'Reply check job failed: ' + e.getTypeName(),
                    RetryService.REPLY_CHECK_KEY,
                    attempt
                ),
                false,
                AccessLevel.USER_MODE
            );
        }
    }
}

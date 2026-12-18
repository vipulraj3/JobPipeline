/**
 * Retries for background reads that failed unexpectedly: the Remotive, Adzuna, Jooble and JSearch job feeds and
 * the Gmail reply check. Each of these only reads data and saves it idempotently, so running one
 * again is safe. Anything that sends email (Gmail sends, the digest) is never retried
 * automatically: an unclear send stays "Needs Review" for a person to check.
 *
 * A failure is written as an Integration Log with Correlation Id "retry:<what>", a retry count
 * and a Next Retry At time (15 minutes, then 1 hour, then 4 hours). runDue() picks up due entries,
 * clears their Next Retry At so each is taken once, and queues the job again. After 3 retries
 * the log stays as a plain error. Nothing runs while Automation Enabled is off.
 */
public with sharing class RetryService {
    public static final String PREFIX = 'retry:';
    public static final String REPLY_CHECK_KEY = 'retry:replycheck';
    public static final Integer MAX_RETRIES = 3;
    private static final List<Integer> DELAY_MINUTES = new List<Integer>{ 15, 60, 240 };
    private static final Set<String> RETRYABLE_FEED_STEPS = new Set<String>{
        'remotive',
        'adzuna',
        'jooble',
        'jsearch'
    };

    @TestVisible
    private static Integer maxPerRun = 10;

    public static Boolean isRetryableFeedStep(String step) {
        return step != null && RETRYABLE_FEED_STEPS.contains(step);
    }

    public static String feedKey(String step) {
        return PREFIX + 'feed:' + step;
    }

    /** Minutes to wait before retry number (attempt + 1), or null when no retry is left. */
    public static Integer delayAfter(Integer attempt) {
        Integer done = attempt == null ? 0 : attempt;
        return done >= MAX_RETRIES ? null : DELAY_MINUTES[done];
    }

    /**
     * An Error log for a failed run. "attempt" is how many retries have already run (0 for the
     * first failure). When a retry is left, Next Retry At is set; otherwise it stays empty.
     */
    public static Integration_Log__c failureLog(
        String source,
        String message,
        String retryKey,
        Integer attempt
    ) {
        Integer done = attempt == null ? 0 : attempt;
        Integer delay = delayAfter(done);
        return new Integration_Log__c(
            Source__c = source,
            Level__c = 'Error',
            Message__c = FeedOpeningSaver.redact(message) == null
                ? null
                : FeedOpeningSaver.redact(message).left(250),
            Correlation_Id__c = retryKey,
            Retry_Count__c = done,
            Next_Retry_At__c = delay == null ? null : Datetime.now().addMinutes(delay)
        );
    }

    public class RunResult {
        @AuraEnabled
        public Integer queued = 0;
        @AuraEnabled
        public Integer skipped = 0;
        @AuraEnabled
        public String message;
    }

    /** Queues every retry that is due. Safe to call often: each log is taken once. */
    public static RunResult runDue() {
        RunResult result = new RunResult();
        if (!JamsSettings.automationEnabled()) {
            result.message = 'Automation is off, so no retries were run.';
            return result;
        }
        Datetime now = Datetime.now();
        String likeKey = PREFIX + '%';
        Integer rowLimit = maxPerRun;
        List<Integration_Log__c> due = [
            SELECT Id, Correlation_Id__c, Retry_Count__c
            FROM Integration_Log__c
            WHERE Next_Retry_At__c != NULL AND Next_Retry_At__c <= :now AND Correlation_Id__c LIKE :likeKey
            WITH USER_MODE
            ORDER BY Next_Retry_At__c ASC
            LIMIT :rowLimit
        ];

        // Take each log first, so a second run cannot queue it again.
        List<Integration_Log__c> taken = new List<Integration_Log__c>();
        for (Integration_Log__c log : due) {
            taken.add(new Integration_Log__c(Id = log.Id, Next_Retry_At__c = null));
        }
        if (!taken.isEmpty()) {
            Database.update(taken, false, AccessLevel.USER_MODE);
        }

        Set<String> started = new Set<String>();
        for (Integration_Log__c log : due) {
            String key = log.Correlation_Id__c;
            Integer nextAttempt = (log.Retry_Count__c == null ? 0 : log.Retry_Count__c.intValue()) + 1;
            if (started.contains(key) || nextAttempt > MAX_RETRIES) {
                result.skipped++;
                continue;
            }
            Queueable job = jobFor(key, nextAttempt);
            if (job == null) {
                result.skipped++;
                continue;
            }
            System.enqueueJob(job);
            started.add(key);
            result.queued++;
        }
        result.message = result.queued == 0
            ? 'No retries were due.'
            : result.queued + (result.queued == 1 ? ' retry queued.' : ' retries queued.');
        return result;
    }

    @TestVisible
    private static Queueable jobFor(String key, Integer attempt) {
        if (key == REPLY_CHECK_KEY) {
            return new ReplyCheckJob(attempt);
        }
        String feedPrefix = PREFIX + 'feed:';
        if (key != null && key.startsWith(feedPrefix)) {
            String step = key.substring(feedPrefix.length());
            return isRetryableFeedStep(step) ? new JobFeedJob(step, attempt) : null;
        }
        return null;
    }
}

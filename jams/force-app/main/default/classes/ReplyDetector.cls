/**
 * Looks for recruiter replies to emails that were sent from JAMS, and records them.
 * It never sends anything and never answers a reply. It only reads Gmail and writes Salesforce records.
 *
 * For each Gmail thread that holds a Sent outbound email, it reads the thread (headers only) and
 * saves every message from someone else, newer than our send, as an Inbound / Received log.
 * A reply is saved once only (key "in:<gmail message id>").
 *
 * Real emails: the application becomes Replied, and the existing lifecycle rules stop follow-ups.
 * Test-mode emails: the reply is recorded but the application status is left alone.
 *
 * All Gmail calls happen first, then all saving, because Salesforce refuses a call after a save.
 */
public with sharing class ReplyDetector {
    public class Summary {
        public Integer threadsChecked = 0;
        public Integer repliesSaved = 0;
        public Integer applicationsMarkedReplied = 0;
        public Integer bouncesSkipped = 0;
        public Integer problems = 0;
        public Boolean needsReconnect = false;
        // True when the run stopped on its callout budget with threads still unchecked.
        public Boolean stoppedEarly = false;
    }

    @TestVisible
    private static Integer maxThreadsPerRun = 20;

    // Salesforce allows 120s of cumulative callout time per transaction.
    private static final Integer CALLOUT_BUDGET_MS = 120000;

    private static final Integer LOOK_BACK_DAYS = 60;

    public static Summary run() {
        Summary summary = new Summary();
        List<String> waiting = new List<String>{ 'Applied', 'Follow-up Due' };
        Datetime cutoff = Datetime.now().addDays(-LOOK_BACK_DAYS);

        List<Communication_Log__c> candidates = [
            SELECT
                Id,
                Job_Application__c,
                Job_Application__r.Status__c,
                Gmail_Thread_Id__c,
                Sent_At__c,
                Test_Mode__c
            FROM Communication_Log__c
            WHERE
                Direction__c = 'Outbound'
                AND Status__c = 'Sent'
                AND Gmail_Thread_Id__c != NULL
                AND Sent_At__c >= :cutoff
                AND (Test_Mode__c = TRUE
                OR Job_Application__r.Status__c IN :waiting)
            WITH USER_MODE
            ORDER BY Reply_Checked_At__c ASC NULLS FIRST, Sent_At__c DESC
            LIMIT 200
        ];

        // One entry per Gmail thread: newest emails first, capped so one run stays within limits.
        Map<String, Communication_Log__c> logByThread = new Map<String, Communication_Log__c>();
        Map<String, Datetime> earliestSent = new Map<String, Datetime>();
        for (Communication_Log__c log : candidates) {
            String threadId = log.Gmail_Thread_Id__c;
            if (!logByThread.containsKey(threadId)) {
                if (logByThread.size() >= maxThreadsPerRun) {
                    continue;
                }
                logByThread.put(threadId, log);
            }
            Datetime known = earliestSent.get(threadId);
            if (known == null || log.Sent_At__c < known) {
                earliestSent.put(threadId, log.Sent_At__c);
            }
        }

        // Phase 1: Gmail calls only.
        Map<String, GmailThreadReader.ReadResult> results = new Map<String, GmailThreadReader.ReadResult>();
        List<Integration_Log__c> notes = new List<Integration_Log__c>();
        Long startedAtMs = System.currentTimeMillis();
        for (String threadId : logByThread.keySet()) {
            Communication_Log__c log = logByThread.get(threadId);
            // One transaction may spend only 120s total on callouts, and Apex exposes no Limits
            // method for time spent, so measure it. Stop while there is room for one more 10s
            // request rather than letting an uncaught LimitException kill the whole run and lose
            // every reply found so far.
            if (
                Limits.getCallouts() >= Limits.getLimitCallouts() - 1 ||
                System.currentTimeMillis() - startedAtMs >
                CALLOUT_BUDGET_MS - 20000
            ) {
                summary.stoppedEarly = true;
                break;
            }
            GmailThreadReader.ReadResult read = GmailThreadReader.readThread(threadId);
            summary.threadsChecked++;
            if (read.needsReconnect) {
                summary.needsReconnect = true;
                notes.add(note(log.Job_Application__c, 'Reply check stopped: ' + read.error));
                break;
            }
            if (!read.ok) {
                summary.problems++;
                notes.add(note(log.Job_Application__c, 'Reply check problem: ' + read.error));
                continue;
            }
            results.put(threadId, read);
        }

        // Phase 2: work out which replies are new.
        List<ReplyToSave> toSave = new List<ReplyToSave>();
        Set<String> keys = new Set<String>();
        for (String threadId : results.keySet()) {
            Communication_Log__c log = logByThread.get(threadId);
            Datetime sentAt = earliestSent.get(threadId);
            for (GmailThreadReader.ThreadMessage msg : results.get(threadId).messages) {
                if (msg.isFromMe || String.isBlank(msg.messageId)) {
                    continue;
                }
                if (msg.receivedAt != null && sentAt != null && msg.receivedAt < sentAt) {
                    continue;
                }
                if (isBounce(msg.fromAddress)) {
                    summary.bouncesSkipped++;
                    continue;
                }
                ReplyToSave item = new ReplyToSave();
                item.threadId = threadId;
                item.source = log;
                item.message = msg;
                item.key = 'in:' + msg.messageId;
                toSave.add(item);
                keys.add(item.key);
            }
        }

        if (!keys.isEmpty()) {
            Set<String> alreadySaved = new Set<String>();
            for (Communication_Log__c existing : [
                SELECT Idempotency_Key__c
                FROM Communication_Log__c
                WHERE Idempotency_Key__c IN :keys
                WITH USER_MODE
            ]) {
                alreadySaved.add(existing.Idempotency_Key__c);
            }
            List<ReplyToSave> fresh = new List<ReplyToSave>();
            for (ReplyToSave item : toSave) {
                if (!alreadySaved.contains(item.key)) {
                    fresh.add(item);
                }
            }
            toSave = fresh;
        }

        // Phase 3: saving.
        saveReplies(toSave, summary, notes);

        // Stamp every thread we actually read, so the next run moves on to the others instead of
        // re-reading the newest 20 for ever and never reaching older threads.
        if (!results.isEmpty()) {
            List<Communication_Log__c> checked = new List<Communication_Log__c>();
            Datetime now = Datetime.now();
            for (String threadId : results.keySet()) {
                checked.add(
                    new Communication_Log__c(Id = logByThread.get(threadId).Id, Reply_Checked_At__c = now)
                );
            }
            Database.update(checked, false, AccessLevel.USER_MODE);
        }

        if (!notes.isEmpty()) {
            Database.insert(notes, false, AccessLevel.USER_MODE);
        }
        return summary;
    }

    private class ReplyToSave {
        String threadId;
        String key;
        Communication_Log__c source;
        GmailThreadReader.ThreadMessage message;
    }

    private static void saveReplies(
        List<ReplyToSave> toSave,
        Summary summary,
        List<Integration_Log__c> notes
    ) {
        if (toSave.isEmpty()) {
            return;
        }
        List<Communication_Log__c> inserts = new List<Communication_Log__c>();
        for (ReplyToSave item : toSave) {
            inserts.add(
                new Communication_Log__c(
                    Job_Application__c = item.source.Job_Application__c,
                    Direction__c = 'Inbound',
                    Type__c = 'Reply',
                    Status__c = 'Received',
                    Subject__c = item.message.subject == null ? null : item.message.subject.left(255),
                    Gmail_Message_Id__c = item.message.messageId,
                    Gmail_Thread_Id__c = item.threadId,
                    Rfc822_Message_Id__c = item.message.rfc822Id,
                    Sent_At__c = item.message.receivedAt,
                    Test_Mode__c = item.source.Test_Mode__c == true,
                    Idempotency_Key__c = item.key
                )
            );
        }
        List<Database.SaveResult> saved = Database.insert(inserts, false, AccessLevel.USER_MODE);

        // Applications to mark Replied (real emails only), with the date of the latest saved reply.
        Map<Id, Date> repliedOn = new Map<Id, Date>();
        for (Integer i = 0; i < saved.size(); i++) {
            ReplyToSave item = toSave[i];
            if (!saved[i].isSuccess()) {
                summary.problems++;
                notes.add(note(item.source.Job_Application__c, 'A reply could not be saved.'));
                continue;
            }
            summary.repliesSaved++;
            Boolean waiting =
                item.source.Job_Application__r.Status__c == 'Applied' ||
                item.source.Job_Application__r.Status__c == 'Follow-up Due';
            if (item.source.Test_Mode__c != true && waiting) {
                Date day = item.message.receivedAt == null ? Date.today() : item.message.receivedAt.date();
                Date current = repliedOn.get(item.source.Job_Application__c);
                if (current == null || day > current) {
                    repliedOn.put(item.source.Job_Application__c, day);
                }
            }
        }

        if (!repliedOn.isEmpty()) {
            List<Job_Application__c> updates = new List<Job_Application__c>();
            for (Id applicationId : repliedOn.keySet()) {
                updates.add(
                    new Job_Application__c(
                        Id = applicationId,
                        Status__c = 'Replied',
                        Last_Reply_Date__c = repliedOn.get(applicationId)
                    )
                );
            }
            for (Database.SaveResult result : Database.update(updates, false, AccessLevel.USER_MODE)) {
                if (result.isSuccess()) {
                    summary.applicationsMarkedReplied++;
                } else {
                    summary.problems++;
                }
            }
        }
    }

    private static Boolean isBounce(String address) {
        return address != null && (address.startsWith('mailer-daemon@') || address.startsWith('postmaster@'));
    }

    private static Integration_Log__c note(Id applicationId, String message) {
        return new Integration_Log__c(
            Source__c = 'Gmail Sync',
            Level__c = 'Warning',
            Message__c = message.left(250),
            Application__c = applicationId
        );
    }
}

/**
 * Emails YOU a short list of your best new job matches. The only recipient is the connected Gmail
 * mailbox itself (read from Gmail's own profile), never a recruiter and never an address typed in.
 * Nothing is applied for and no application is touched. Each opening is included once.
 *
 * Included: score >= 60, status Verification Pending / Open / Shortlisted, not emailed before. Best 10 first.
 * At most one digest per 20 hours, however it is started. Callouts first, then saving.
 */
public with sharing class JobDigest {
    @TestVisible
    private static final Integer MIN_SCORE = 60;
    @TestVisible
    private static final Integer MAX_JOBS = 10;
    @TestVisible
    private static final Integer MIN_HOURS_BETWEEN_DIGESTS = 20;
    @TestVisible
    private static final String SENT_PREFIX = 'Job digest sent: ';
    @TestVisible
    private static final String UNCLEAR_PREFIX = 'Job digest unclear: ';
    @TestVisible
    private static final String FAILED_PREFIX = 'Job digest failed: ';
    // Marks a digest whose outcome was sent-or-unknown. A clear failure is NOT marked, so it
    // can be attempted again; anything unclear blocks a resend until a person looks.
    @TestVisible
    private static final String DONE_KEY = 'digest:done';
    private static final String SEND_ENDPOINT = 'callout:Gmail_API/gmail/v1/users/me/messages/send';

    public class Summary {
        public Boolean sent = false;
        public Integer jobsIncluded = 0;
        public String message;
    }

    public class Content {
        public String subject;
        public String body;
        public List<Id> openingIds = new List<Id>();
    }

    public static Summary sendNow() {
        Summary s = new Summary();
        if (sentRecently()) {
            s.message =
                'A digest was already sent in the last ' +
                MIN_HOURS_BETWEEN_DIGESTS +
                ' hours. Nothing was sent.';
            return s;
        }
        Content content = build();
        if (content.openingIds.isEmpty()) {
            s.message =
                'No new important jobs right now (score ' +
                MIN_SCORE +
                ' or more). Nothing was sent.';
            return s;
        }

        GmailConnection.Status status = GmailConnection.getStatus();
        if (!status.connected || String.isBlank(status.email)) {
            write('Warning', FAILED_PREFIX + 'Gmail is not connected. Reconnect, then try again.');
            s.message = 'Gmail is not connected. Reconnect it, then try again. Nothing was sent.';
            return s;
        }

        MimeMessageBuilder.Result mime;
        try {
            mime = MimeMessageBuilder.build(status.email, content.subject, content.body, null, null);
        } catch (MimeMessageBuilder.MimeException e) {
            write('Warning', FAILED_PREFIX + e.getMessage());
            s.message = 'The digest could not be prepared: ' + e.getMessage();
            return s;
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint(SEND_ENDPOINT);
        req.setMethod('POST');
        req.setTimeout(20000);
        req.setHeader('Content-Type', 'application/json');
        req.setBody(JSON.serialize(new Map<String, String>{ 'raw' => mime.raw }));

        Integer code;
        try {
            code = new Http().send(req).getStatusCode();
        } catch (CalloutException e) {
            write('Warning', UNCLEAR_PREFIX + 'the send call did not finish. Check your Gmail Sent folder.');
            s.message = 'The send call did not finish, so the result is unknown. Check your Gmail Sent folder.';
            return s;
        }

        if (code == 200) {
            markIncluded(content.openingIds);
            s.sent = true;
            s.jobsIncluded = content.openingIds.size();
            s.message = 'Digest sent to your own mailbox with ' + s.jobsIncluded + ' job(s).';
            write('Info', SENT_PREFIX + s.jobsIncluded + ' job(s).');
        } else if (code >= 500 || code == 408) {
            write(
                'Warning',
                UNCLEAR_PREFIX + 'Gmail answered HTTP ' + code + '. Check your Gmail Sent folder.'
            );
            s.message =
                'Gmail answered HTTP ' +
                code +
                ', so the result is unknown. Check your Gmail Sent folder.';
        } else {
            write('Warning', FAILED_PREFIX + 'Gmail refused the message (HTTP ' + code + ').');
            s.message = 'Gmail refused the message (HTTP ' + code + '). Nothing was marked as sent.';
        }
        return s;
    }

    @TestVisible
    private static Content build() {
        Integer minScore = MIN_SCORE;
        Integer maxJobs = MAX_JOBS;
        List<Job_Opening__c> openings = [
            SELECT Id, Name, Company__r.Name, Location__c, Source__c, Match_Score__c, Job_URL__c
            FROM Job_Opening__c
            WHERE
                Match_Score__c >= :minScore
                AND Digest_Sent_On__c = NULL
                AND Status__c IN ('Verification Pending', 'Open', 'Shortlisted')
            WITH USER_MODE
            ORDER BY Match_Score__c DESC, CreatedDate DESC
            LIMIT :maxJobs
        ];
        Content c = new Content();
        if (openings.isEmpty()) {
            return c;
        }
        String orgUrl = URL.getOrgDomainUrl().toExternalForm();
        List<String> lines = new List<String>();
        lines.add('Your best new Salesforce job matches (' + openings.size() + ')');
        lines.add('');
        Integer n = 1;
        for (Job_Opening__c o : openings) {
            c.openingIds.add(o.Id);
            lines.add(
                n + '. ' + o.Name + ' - ' + (o.Company__r == null ? 'Unknown company' : o.Company__r.Name)
            );
            lines.add(
                '   Score ' +
                    o.Match_Score__c +
                    ' | ' +
                    (o.Location__c == null ? 'No location' : o.Location__c) +
                    ' | Source: ' +
                    (o.Source__c == null ? 'not set' : o.Source__c)
            );
            if (String.isNotBlank(o.Job_URL__c)) {
                lines.add('   Job link: ' + o.Job_URL__c);
            }
            lines.add('   In JAMS: ' + orgUrl + '/lightning/r/Job_Opening__c/' + o.Id + '/view');
            lines.add('');
            n++;
        }
        lines.add('These are suggestions only. Nothing was applied for and nothing was sent to anyone else.');
        lines.add(
            'Review each opening in JAMS before you apply. Scores are rule-based: preferred company, Salesforce skills, 0-2 years, your cities, remote jobs open to India.'
        );
        c.subject =
            'JAMS: ' +
            openings.size() +
            ' new job match' +
            (openings.size() == 1 ? '' : 'es') +
            ' (' +
            Datetime.now().format('d MMM yyyy') +
            ')';
        c.body = String.join(lines, '\n');
        return c;
    }

    @TestVisible
    // Gates an actual email, so this must fail CLOSED. One targeted query, no paging.
    private static Boolean sentRecently() {
        return FeedOpeningSaver.fetchedWithin(DONE_KEY, MIN_HOURS_BETWEEN_DIGESTS);
    }

    private static void markIncluded(List<Id> ids) {
        List<Job_Opening__c> changes = new List<Job_Opening__c>();
        for (Id openingId : ids) {
            changes.add(new Job_Opening__c(Id = openingId, Digest_Sent_On__c = Date.today()));
        }
        Database.update(changes, false, AccessLevel.USER_MODE);
    }

    private static void write(String level, String message) {
        // Only a sent or unclear outcome marks the digest done.
        String runKey = (message.startsWith(SENT_PREFIX) || message.startsWith(UNCLEAR_PREFIX))
            ? DONE_KEY
            : null;
        FeedOpeningSaver.log(level, message, runKey);
    }
}

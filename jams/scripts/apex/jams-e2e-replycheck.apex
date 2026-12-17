// JAMS Phase 21: after the test recipient replies, reads the Gmail thread once and records the reply.
// It only reads Gmail and saves the reply. It sends nothing and works with Automation off.
// Run: sf apex run --file scripts/apex/jams-e2e-replycheck.apex -o jams-dev | grep JAMSE2E

void say(String text) { System.debug(LoggingLevel.ERROR, 'JAMSE2E ' + text); }

ReplyDetector.Summary s = ReplyDetector.run();
say('Threads checked: ' + s.threadsChecked + ', replies saved: ' + s.repliesSaved + ', problems: ' + s.problems
    + (s.needsReconnect ? ' (Gmail needs reconnecting)' : ''));

for (Communication_Log__c log : [
    SELECT Subject__c, Sent_At__c, Suggested_Category__c, Suggestion_Confidence__c, Suggestion_Reason__c,
           Job_Application__r.Name, Job_Application__r.Status__c
    FROM Communication_Log__c
    WHERE Direction__c = 'Inbound' AND Gmail_Message_Id__c != null
    ORDER BY CreatedDate DESC LIMIT 3
]) {
    say('Reply on ' + log.Job_Application__r.Name + ' (status ' + log.Job_Application__r.Status__c + '): "'
        + log.Subject__c + '" -> ' + log.Suggested_Category__c + ' ' + log.Suggestion_Confidence__c + '% | '
        + log.Suggestion_Reason__c);
}

/**
 * Saves a previewed email as a Draft Communication Log. It never sends anything.
 *
 * - Uses EmailComposer.preview, so every refusal there (no recruiter, opted out, unverified or
 *   missing address, missing template) also stops a draft from being saved.
 * - One live email per application and template type: if one is already Approved, Sent or Needs
 *   Review, no new draft is made. If a Draft exists, it is refreshed instead of duplicated.
 * - Failed emails do not block a new draft.
 */
public with sharing class EmailDraftService {
    public class DraftResult {
        @AuraEnabled
        public Boolean saved = false;
        @AuraEnabled
        public Boolean refreshed = false;
        @AuraEnabled
        public Id logId;
        @AuraEnabled
        public String message;
    }

    @AuraEnabled
    public static DraftResult saveDraft(Id applicationId, String templateType) {
        DraftResult result = new DraftResult();

        EmailComposer.Preview preview = EmailComposer.preview(applicationId, templateType);
        if (!preview.ready) {
            result.message = preview.problem;
            return result;
        }
        if (preview.subject.length() > 255) {
            result.message = 'The subject is longer than 255 characters. Shorten the template subject.';
            return result;
        }

        List<Communication_Log__c> existing = [
            SELECT Id, Status__c
            FROM Communication_Log__c
            WHERE
                Job_Application__c = :applicationId
                AND Direction__c = 'Outbound'
                AND Type__c = :templateType
                AND Status__c IN ('Draft', 'Approved', 'Sent', 'Needs Review')
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 20
        ];
        Id draftId;
        for (Communication_Log__c log : existing) {
            if (log.Status__c == 'Draft') {
                draftId = draftId == null ? log.Id : draftId;
            } else {
                result.message =
                    'An email of this type is already ' +
                    log.Status__c +
                    ' for this application, so no new draft was made.';
                return result;
            }
        }

        if (draftId != null) {
            // Update a fresh record with only the changed fields (user-mode update rejects
            // non-editable fields such as the master-detail parent).
            Communication_Log__c refreshedLog = new Communication_Log__c(
                Id = draftId,
                Subject__c = preview.subject,
                Body__c = preview.body,
                To_Email__c = preview.recipient,
                Test_Mode__c = JamsSettings.testMode()
            );
            Database.SaveResult sr = Database.update(refreshedLog, false, AccessLevel.USER_MODE);
            if (!sr.isSuccess()) {
                result.message = 'The draft could not be updated: ' + firstError(sr);
                return result;
            }
            result.saved = true;
            result.refreshed = true;
            result.logId = draftId;
            result.message = 'The existing draft was refreshed.';
            return result;
        }

        Communication_Log__c draft = new Communication_Log__c(
            Job_Application__c = applicationId,
            Direction__c = 'Outbound',
            Type__c = templateType,
            Status__c = 'Draft',
            Subject__c = preview.subject,
            Body__c = preview.body,
            To_Email__c = preview.recipient,
            Test_Mode__c = JamsSettings.testMode(),
            Idempotency_Key__c = 'draft:' +
                applicationId +
                ':' +
                templateType +
                ':' +
                Datetime.now().getTime()
        );
        Database.SaveResult sr = Database.insert(draft, false, AccessLevel.USER_MODE);
        if (!sr.isSuccess()) {
            result.message = 'The draft could not be saved: ' + firstError(sr);
            return result;
        }
        result.saved = true;
        result.logId = draft.Id;
        result.message = 'Draft saved. Nothing was sent.';
        return result;
    }

    private static String firstError(Database.SaveResult sr) {
        return sr.getErrors().isEmpty() ? 'unknown error' : sr.getErrors()[0].getMessage();
    }
}

/**
 * Finds the file attached to a Resume Version record and checks that it is safe to email.
 * Rules: the newest file linked to the record wins; it must be a PDF; it must be at most
 * 1 MB (email attachments are base64-encoded and Apex memory is limited); the file name is
 * cleaned so it cannot carry line breaks or odd characters into an email header.
 * It only reads. It never changes any record.
 */
public with sharing class ResumeFileService {
    public class ResumeException extends Exception {
    }

    public class ResumeFile {
        public String fileName;
        public Blob content;
        public Integer sizeBytes;
        public Id contentVersionId;
    }

    // Kept in step with MimeMessageBuilder: rejecting here gives a clear message before the
    // file is ever loaded into memory. Tests lower it to avoid building a huge file.
    @TestVisible
    private static Integer maxBytes = 512 * 1024;

    public static ResumeFile load(Id resumeVersionId) {
        if (resumeVersionId == null) {
            throw new ResumeException('No resume version was given.');
        }
        Set<Id> documentIds = new Set<Id>();
        for (ContentDocumentLink link : [
            SELECT ContentDocumentId
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :resumeVersionId
            WITH USER_MODE
        ]) {
            documentIds.add(link.ContentDocumentId);
        }
        if (documentIds.isEmpty()) {
            throw new ResumeException('This resume version has no file. Upload a PDF to its Files list.');
        }

        // Check the newest file's details before loading its content into memory.
        List<ContentVersion> newest = [
            SELECT Id, Title, FileExtension, ContentSize
            FROM ContentVersion
            WHERE ContentDocumentId IN :documentIds AND IsLatest = TRUE
            WITH USER_MODE
            ORDER BY CreatedDate DESC, Id DESC
            LIMIT 1
        ];
        if (newest.isEmpty()) {
            throw new ResumeException('This resume version has no readable file.');
        }
        ContentVersion meta = newest[0];
        if (String.isBlank(meta.FileExtension) || meta.FileExtension.toLowerCase() != 'pdf') {
            throw new ResumeException('The resume file must be a PDF.');
        }
        if (meta.ContentSize == null || meta.ContentSize <= 0) {
            throw new ResumeException('The resume file is empty.');
        }
        if (meta.ContentSize > maxBytes) {
            throw new ResumeException(
                'The resume file is larger than ' + describeLimit() + '. Save a smaller PDF.'
            );
        }

        ContentVersion full = [SELECT Id, VersionData FROM ContentVersion WHERE Id = :meta.Id WITH USER_MODE];
        ResumeFile file = new ResumeFile();
        file.contentVersionId = meta.Id;
        file.content = full.VersionData;
        file.sizeBytes = meta.ContentSize;
        file.fileName = safeFileName(meta.Title) + '.pdf';
        return file;
    }

    private static String describeLimit() {
        return maxBytes >= 1024 ? (maxBytes / 1024) + ' KB' : maxBytes + ' bytes';
    }

    @TestVisible
    private static String safeFileName(String title) {
        String cleaned = String.isBlank(title) ? 'Resume' : title.trim();
        if (cleaned.toLowerCase().endsWith('.pdf')) {
            cleaned = cleaned.substring(0, cleaned.length() - 4);
        }
        cleaned = cleaned.replaceAll('[^A-Za-z0-9._ -]', '_');
        if (cleaned.length() > 80) {
            cleaned = cleaned.substring(0, 80);
        }
        return String.isBlank(cleaned) ? 'Resume' : cleaned;
    }
}

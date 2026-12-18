@IsTest
private class ResumeFileServiceTest {
    private static Resume_Version__c makeResume() {
        Resume_Version__c resume = new Resume_Version__c(Name = 'Test CV');
        insert resume;
        return resume;
    }

    private static void attach(Resume_Version__c resume, String title, String pathOnClient, Blob data) {
        ContentVersion version = new ContentVersion(
            Title = title,
            PathOnClient = pathOnClient,
            VersionData = data
        );
        insert version;
        Id documentId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version.Id]
        .ContentDocumentId;
        insert new ContentDocumentLink(
            LinkedEntityId = resume.Id,
            ContentDocumentId = documentId,
            ShareType = 'V'
        );
    }

    private static void assertRejected(Id resumeId, String expectedPart) {
        try {
            ResumeFileService.load(resumeId);
            Assert.fail('Expected a ResumeException');
        } catch (ResumeFileService.ResumeException e) {
            Assert.isTrue(e.getMessage().contains(expectedPart), e.getMessage());
        }
    }

    @IsTest
    static void loadsAPdf() {
        Resume_Version__c resume = makeResume();
        attach(resume, 'My CV', 'My CV.pdf', Blob.valueOf('%PDF-1.4 test'));

        ResumeFileService.ResumeFile file = ResumeFileService.load(resume.Id);

        Assert.areEqual('My CV.pdf', file.fileName);
        Assert.areEqual(Blob.valueOf('%PDF-1.4 test').size(), file.sizeBytes);
        Assert.areEqual('%PDF-1.4 test', file.content.toString());
        Assert.isNotNull(file.contentVersionId);
    }

    @IsTest
    static void noFileIsRejected() {
        assertRejected(makeResume().Id, 'no file');
    }

    @IsTest
    static void missingIdIsRejected() {
        assertRejected(null, 'No resume version');
    }

    @IsTest
    static void nonPdfIsRejected() {
        Resume_Version__c resume = makeResume();
        attach(resume, 'My CV', 'My CV.docx', Blob.valueOf('word'));
        assertRejected(resume.Id, 'PDF');
    }

    @IsTest
    static void tooLargeIsRejected() {
        ResumeFileService.maxBytes = 50;
        Resume_Version__c resume = makeResume();
        attach(resume, 'Big CV', 'Big CV.pdf', Blob.valueOf('x'.repeat(51)));
        assertRejected(resume.Id, 'larger than');
    }

    @IsTest
    static void fileNameIsCleaned() {
        Assert.areEqual('R_sum_ _final__', ResumeFileService.safeFileName('Résumé (final)!'));
        Assert.areEqual('Resume', ResumeFileService.safeFileName('   '));
        Assert.areEqual('Resume', ResumeFileService.safeFileName(null));
        Assert.areEqual('My CV', ResumeFileService.safeFileName('My CV.pdf'));
        Assert.areEqual('a_b', ResumeFileService.safeFileName('a\r\nb'.replace('\r\n', '/')));
        Assert.isFalse(ResumeFileService.safeFileName('x'.repeat(200)).length() > 80);
    }
}

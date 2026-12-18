@IsTest
private class ReplyClassifierTest {
    @IsTest
    static void autoReplyIsRecognised() {
        ReplyClassifier.Result r = ReplyClassifier.classify(
            'Automatic reply: Application',
            'I am out of the office until Monday.'
        );
        Assert.areEqual(ReplyClassifier.AUTO_REPLY, r.category);
        Assert.isTrue(r.confidence >= 65);
    }

    @IsTest
    static void offerIsRecognised() {
        ReplyClassifier.Result r = ReplyClassifier.classify(
            'Your offer letter',
            'We are pleased to offer you the role.'
        );
        Assert.areEqual(ReplyClassifier.OFFER, r.category);
        Assert.areEqual('Offer', ReplyClassifier.applicationStatusFor(r.category));
    }

    @IsTest
    static void rejectionBeatsAMentionOfInterview() {
        ReplyClassifier.Result r = ReplyClassifier.classify(
            'Update on your application',
            'Thank you for your interview. Unfortunately we will not be moving forward and chose other candidates.'
        );
        Assert.areEqual(ReplyClassifier.REJECTION, r.category);
        Assert.areEqual('Rejected', ReplyClassifier.applicationStatusFor(r.category));
        Assert.isTrue(r.reason.startsWith('Matched: '));
    }

    @IsTest
    static void interviewInviteIsRecognised() {
        ReplyClassifier.Result r = ReplyClassifier.classify(
            'Interview for Salesforce Developer',
            'Please share your availability for a phone screen.'
        );
        Assert.areEqual(ReplyClassifier.INTERVIEW, r.category);
        Assert.isNull(ReplyClassifier.applicationStatusFor(r.category));
    }

    @IsTest
    static void infoRequestIsRecognised() {
        ReplyClassifier.Result r = ReplyClassifier.classify(
            'Re: Application',
            'Could you share your notice period and expected CTC?'
        );
        Assert.areEqual(ReplyClassifier.INFO, r.category);
    }

    @IsTest
    static void unknownOrBlankTextIsOther() {
        ReplyClassifier.Result r = ReplyClassifier.classify(null, null);
        Assert.areEqual(ReplyClassifier.OTHER, r.category);
        Assert.areEqual(20, r.confidence);
        Assert.areEqual(
            ReplyClassifier.OTHER,
            ReplyClassifier.classify('Hello', 'Thanks for writing.').category
        );
    }

    @IsTest
    static void confidenceIsCappedAt95() {
        ReplyClassifier.Result r = ReplyClassifier.classify(
            'Unfortunately',
            'regret to inform, not moving forward, other candidates, position has been filled, not been selected'
        );
        Assert.areEqual(95, r.confidence);
    }
}

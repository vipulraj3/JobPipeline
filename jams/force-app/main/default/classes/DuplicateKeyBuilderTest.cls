@IsTest
private class DuplicateKeyBuilderTest {

    @IsTest
    static void normalizeTrimsLowercasesAndCollapsesSpaces() {
        Assert.areEqual('a b c', DuplicateKeyBuilder.normalize('  A   B  C '));
        Assert.areEqual('', DuplicateKeyBuilder.normalize(null));
        Assert.areEqual('', DuplicateKeyBuilder.normalize('   '));
    }

    @IsTest
    static void openingKeyJoinsParts() {
        Assert.areEqual(
            'acme|salesforce developer|pune',
            DuplicateKeyBuilder.forOpening('Acme', 'Salesforce  Developer', 'PUNE')
        );
    }

    @IsTest
    static void longOpeningKeyIsFittedAndDeterministic() {
        String longName = 'x'.repeat(200);
        String key = DuplicateKeyBuilder.forOpening(longName, 'dev', 'pune');
        Assert.areEqual(DuplicateKeyBuilder.OPENING_KEY_MAX, key.length());
        Assert.areEqual(key, DuplicateKeyBuilder.forOpening(longName, 'dev', 'pune'));
        Assert.areNotEqual(key, DuplicateKeyBuilder.forOpening(longName, 'dev', 'noida'));
    }

    @IsTest
    static void applicationKeyUsesOpeningAndChannel() {
        Id fakeId = '001000000000001AAA';
        Assert.isNull(DuplicateKeyBuilder.forApplication(null, 'Email'));
        Assert.areEqual('001000000000001AAA|email', DuplicateKeyBuilder.forApplication(fakeId, 'Email'));
        Assert.areEqual('001000000000001AAA|unspecified', DuplicateKeyBuilder.forApplication(fakeId, null));
    }
}

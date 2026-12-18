@IsTest
private class TemplateRendererTest {
    private static void assertThrows(String template, Map<String, String> values, String expectedPart) {
        try {
            TemplateRenderer.render(template, values);
            Assert.fail('Expected a TemplateException');
        } catch (TemplateRenderer.TemplateException e) {
            Assert.isTrue(e.getMessage().contains(expectedPart), e.getMessage());
        }
    }

    @IsTest
    static void fillsPlaceholders() {
        String out = TemplateRenderer.render(
            'Hello {{Recruiter_First_Name}}, I am interested in {{Job_Title}} at {{Company}}.',
            new Map<String, String>{
                'Recruiter_First_Name' => 'Asha',
                'Job_Title' => 'Salesforce Developer',
                'Company' => 'Acme'
            }
        );
        Assert.areEqual('Hello Asha, I am interested in Salesforce Developer at Acme.', out);
    }

    @IsTest
    static void allowsSpacesAndRepeats() {
        String out = TemplateRenderer.render(
            '{{ Company }} and again {{Company}}',
            new Map<String, String>{ 'Company' => 'Acme' }
        );
        Assert.areEqual('Acme and again Acme', out);
    }

    @IsTest
    static void missingOrBlankValuesAreListedAndRefused() {
        assertThrows(
            '{{Company}} {{Job_Title}}',
            new Map<String, String>{ 'Company' => 'Acme' },
            'Job_Title'
        );
        assertThrows('{{Company}}', new Map<String, String>{ 'Company' => '   ' }, 'Company');
        assertThrows('{{Company}}', null, 'Company');
    }

    @IsTest
    static void malformedPlaceholderIsRefused() {
        assertThrows('Hello {{Company', new Map<String, String>{ 'Company' => 'Acme' }, 'malformed');
        assertThrows('Hello {{Comp any}}', new Map<String, String>{ 'Company' => 'Acme' }, 'malformed');
    }

    @IsTest
    static void emptyTemplateIsRefused() {
        assertThrows('', new Map<String, String>(), 'empty');
        assertThrows(null, new Map<String, String>(), 'empty');
    }

    @IsTest
    static void valuesAreNotScannedAgain() {
        String out = TemplateRenderer.render(
            'Hi {{Name}}',
            new Map<String, String>{ 'Name' => '{{Secret}}' }
        );
        Assert.areEqual('Hi {{Secret}}', out);
    }

    @IsTest
    static void subjectLineBreaksBecomeSpaces() {
        String out = TemplateRenderer.renderSubject(
            'Application: {{Job_Title}}',
            new Map<String, String>{ 'Job_Title' => 'Dev\r\nBcc: x@y.com' }
        );
        Assert.isFalse(out.contains('\r') || out.contains('\n'));
        Assert.areEqual('Application: Dev Bcc: x@y.com', out);
        Assert.areEqual(
            new Set<String>{ 'Company', 'Job_Title' },
            TemplateRenderer.tokensIn('{{Company}} {{ Job_Title }} {{Company}}')
        );
    }
}

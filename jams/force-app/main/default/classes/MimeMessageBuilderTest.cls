@IsTest
private class MimeMessageBuilderTest {
    private static String decodeRaw(String raw) {
        String b64 = raw.replace('-', '+').replace('_', '/');
        while (Math.mod(b64.length(), 4) != 0) {
            b64 += '=';
        }
        return EncodingUtil.base64Decode(b64).toString();
    }

    private static String bodyOf(String message) {
        String encoded = message.substringAfter('\r\n\r\n').replace('\r\n', '');
        return EncodingUtil.base64Decode(encoded).toString();
    }

    private static void assertRejected(String to, String subject, String body, String parent, String refs) {
        try {
            MimeMessageBuilder.build(to, subject, body, parent, refs);
            Assert.fail('Expected a MimeException');
        } catch (MimeMessageBuilder.MimeException e) {
            Assert.isNotNull(e.getMessage());
        }
    }

    @IsTest
    static void buildsBasicMessage() {
        MimeMessageBuilder.Result r = MimeMessageBuilder.build(
            'a@example.com',
            'Hello',
            'Hi there',
            null,
            null
        );
        String msg = decodeRaw(r.raw);
        Assert.isTrue(msg.contains('To: a@example.com\r\n'));
        Assert.isTrue(msg.contains('Subject: Hello\r\n'));
        Assert.isTrue(msg.contains('Message-ID: ' + r.messageId + '\r\n'));
        Assert.isTrue(msg.contains('Content-Transfer-Encoding: base64'));
        Assert.isFalse(msg.contains('In-Reply-To'));
        Assert.areEqual('Hi there', bodyOf(msg));
    }

    @IsTest
    static void rawIsUrlSafe() {
        MimeMessageBuilder.Result r = MimeMessageBuilder.build(
            'a@example.com',
            'Hello',
            'Hi ??? >>> there',
            null,
            null
        );
        Assert.isFalse(r.raw.contains('+'));
        Assert.isFalse(r.raw.contains('/'));
        Assert.isFalse(r.raw.contains('='));
    }

    @IsTest
    static void nonAsciiSubjectIsEncoded() {
        MimeMessageBuilder.Result r = MimeMessageBuilder.build(
            'a@example.com',
            'Café role',
            'Body',
            null,
            null
        );
        String msg = decodeRaw(r.raw);
        Assert.isTrue(msg.contains('Subject: =?UTF-8?B?'));
    }

    @IsTest
    static void longBodyLinesStayShort() {
        String body = 'x'.repeat(600);
        MimeMessageBuilder.Result r = MimeMessageBuilder.build('a@example.com', 'Hello', body, null, null);
        String msg = decodeRaw(r.raw);
        for (String line : msg.split('\r\n')) {
            Assert.isTrue(line.length() <= 76, 'Line too long: ' + line.length());
        }
        Assert.areEqual(body, bodyOf(msg));
    }

    @IsTest
    static void replyAddsThreadHeaders() {
        MimeMessageBuilder.Result r = MimeMessageBuilder.build(
            'a@example.com',
            'Re: Hello',
            'Following up',
            '<parent@x.com>',
            null
        );
        String msg = decodeRaw(r.raw);
        Assert.isTrue(msg.contains('In-Reply-To: <parent@x.com>\r\n'));
        Assert.isTrue(msg.contains('References: <parent@x.com>\r\n'));
    }

    @IsTest
    static void replyKeepsGivenReferences() {
        MimeMessageBuilder.Result r = MimeMessageBuilder.build(
            'a@example.com',
            'Re: Hello',
            'Following up',
            '<two@x.com>',
            '<one@x.com> <two@x.com>'
        );
        String msg = decodeRaw(r.raw);
        Assert.isTrue(msg.contains('References: <one@x.com> <two@x.com>\r\n'));
    }

    @IsTest
    static void messageIdsAreUnique() {
        MimeMessageBuilder.Result one = MimeMessageBuilder.build(
            'a@example.com',
            'Hello',
            'Body',
            null,
            null
        );
        MimeMessageBuilder.Result two = MimeMessageBuilder.build(
            'a@example.com',
            'Hello',
            'Body',
            null,
            null
        );
        Assert.areNotEqual(one.messageId, two.messageId);
        Assert.isTrue(one.messageId.startsWith('<') && one.messageId.endsWith('>'));
    }

    @IsTest
    static void rejectsBadInput() {
        assertRejected(null, 'Hello', 'Body', null, null);
        assertRejected('not-an-email', 'Hello', 'Body', null, null);
        assertRejected('a@example.com\r\nBcc: x@y.com', 'Hello', 'Body', null, null);
        assertRejected('a@example.com', '', 'Body', null, null);
        assertRejected('a@example.com', 'Hi\r\nBcc: x@y.com', 'Body', null, null);
        assertRejected('a@example.com', 'Hello', '   ', null, null);
        // Subject cap is 255, matching Communication_Log__c.Subject__c.
        assertRejected('a@example.com', 'x'.repeat(256), 'Body', null, null);
        assertRejected('a@example.com', 'Hello', 'Body', 'no-brackets', null);
        assertRejected('a@example.com', 'Hello', 'Body', '<a@x.com>\r\nBcc: z@z.com', null);
        assertRejected('a@example.com', 'Hello', 'Body', '<a@x.com>', '<a@x.com> bad');
    }

    private static String attachmentPart(String message) {
        String afterHeaders = message.substringAfter(
            'filename="CV.pdf"\r\nContent-Transfer-Encoding: base64\r\n\r\n'
        );
        return EncodingUtil.base64Decode(afterHeaders.substringBefore('\r\n--').replace('\r\n', ''))
            .toString();
    }

    @IsTest
    static void attachesAPdf() {
        MimeMessageBuilder.Result r = MimeMessageBuilder.build(
            'a@example.com',
            'Hello',
            'Hi there',
            null,
            null,
            'CV.pdf',
            Blob.valueOf('%PDF-1.4 resume')
        );
        String msg = decodeRaw(r.raw);
        Assert.isTrue(msg.contains('Content-Type: multipart/mixed; boundary="'));
        Assert.isTrue(msg.contains('Content-Type: application/pdf; name="CV.pdf"'));
        Assert.isTrue(msg.contains('Content-Disposition: attachment; filename="CV.pdf"'));
        Assert.areEqual('%PDF-1.4 resume', attachmentPart(msg));
        Assert.isTrue(msg.trim().endsWith('--'));
        Assert.isFalse(r.raw.contains('+') || r.raw.contains('/') || r.raw.contains('='));
    }

    @IsTest
    static void attachmentKeepsBodyAndReplyHeaders() {
        MimeMessageBuilder.Result r = MimeMessageBuilder.build(
            'a@example.com',
            'Re: Hello',
            'Following up',
            '<p@x.com>',
            null,
            'CV.pdf',
            Blob.valueOf('pdf')
        );
        String msg = decodeRaw(r.raw);
        Assert.isTrue(msg.contains('In-Reply-To: <p@x.com>\r\n'));
        Assert.isTrue(msg.contains(EncodingUtil.base64Encode(Blob.valueOf('Following up'))));
    }

    @IsTest
    static void attachmentLinesStayShort() {
        MimeMessageBuilder.Result r = MimeMessageBuilder.build(
            'a@example.com',
            'Hello',
            'Body',
            null,
            null,
            'CV.pdf',
            Blob.valueOf('y'.repeat(5000))
        );
        for (String line : decodeRaw(r.raw).split('\r\n')) {
            Assert.isTrue(line.length() <= 110, 'Line too long: ' + line.length());
        }
        Assert.areEqual('y'.repeat(5000), attachmentPart(decodeRaw(r.raw)));
    }

    @IsTest
    static void noAttachmentStillPlainText() {
        MimeMessageBuilder.Result r = MimeMessageBuilder.build(
            'a@example.com',
            'Hello',
            'Hi',
            null,
            null,
            null,
            null
        );
        String msg = decodeRaw(r.raw);
        Assert.isFalse(msg.contains('multipart'));
        Assert.isTrue(msg.contains('Content-Type: text/plain'));
    }

    @IsTest
    static void rejectsBadAttachments() {
        Blob pdf = Blob.valueOf('pdf');
        List<String> badNames = new List<String>{
            'CV.docx',
            'CV',
            '../CV.pdf',
            'C"V.pdf',
            'CV\r\n.pdf',
            'a;b.pdf',
            ''
        };
        for (String name : badNames) {
            try {
                MimeMessageBuilder.build('a@example.com', 'Hello', 'Body', null, null, name, pdf);
                Assert.fail('Expected rejection of name: ' + name);
            } catch (MimeMessageBuilder.MimeException e) {
                Assert.isNotNull(e.getMessage());
            }
        }
        try {
            MimeMessageBuilder.build('a@example.com', 'Hello', 'Body', null, null, 'CV.pdf', null);
            Assert.fail('Expected rejection of missing content');
        } catch (MimeMessageBuilder.MimeException e) {
            Assert.isTrue(e.getMessage().contains('empty'));
        }
        MimeMessageBuilder.maxAttachmentBytes = 10;
        try {
            MimeMessageBuilder.build(
                'a@example.com',
                'Hello',
                'Body',
                null,
                null,
                'CV.pdf',
                Blob.valueOf('x'.repeat(11))
            );
            Assert.fail('Expected rejection of a large attachment');
        } catch (MimeMessageBuilder.MimeException e) {
            Assert.isTrue(e.getMessage().contains('larger than'), e.getMessage());
        }
    }
}

/**
 * Builds the raw email text that the Gmail API expects (RFC 2822, then base64url).
 * Pure text work: it never calls Gmail, never sends, and never touches tokens.
 * No From header is set; Gmail uses the connected mailbox.
 * It can attach one PDF (the resume): the message then becomes multipart/mixed.
 */
public with sharing class MimeMessageBuilder {
    public class MimeException extends Exception {
    }

    public class Result {
        public String raw; // base64url, ready for the Gmail send request
        public String messageId; // the Message-ID we put in the header
    }

    private static final String CRLF = '\r\n';
    // Matches Communication_Log__c.Subject__c (255). They disagreed before, so a 201-255
    // character subject passed planning and the database and then failed at send time.
    public static final Integer MAX_SUBJECT_LENGTH = 255;
    // 512 KB. build() chains ~6 copies of the encoded string (base64 -> wrap -> concat -> blob
    // -> base64 -> 3x replace); at the old 1 MB cap that approached the 12 MB async heap limit.
    @TestVisible
    private static Integer maxAttachmentBytes = 512 * 1024;
    private static final Pattern PDF_NAME_PATTERN = Pattern.compile(
        '^[A-Za-z0-9._ \\-]{1,100}\\.[Pp][Dd][Ff]$'
    );
    private static final Pattern EMAIL_PATTERN = Pattern.compile(
        '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$'
    );

    public static Result build(
        String toAddress,
        String subject,
        String body,
        String inReplyTo,
        String references
    ) {
        return build(toAddress, subject, body, inReplyTo, references, null, null);
    }

    public static Result build(
        String toAddress,
        String subject,
        String body,
        String inReplyTo,
        String references,
        String attachmentName,
        Blob attachmentContent
    ) {
        String to = toAddress == null ? null : toAddress.trim();
        if (String.isBlank(to) || !EMAIL_PATTERN.matcher(to).matches()) {
            throw new MimeException('The recipient address is not valid.');
        }
        if (String.isBlank(subject)) {
            throw new MimeException('The subject is empty.');
        }
        if (subject.length() > MAX_SUBJECT_LENGTH) {
            throw new MimeException('The subject is too long.');
        }
        if (String.isBlank(body)) {
            throw new MimeException('The message body is empty.');
        }
        rejectLineBreaks(subject, 'subject');
        Boolean hasAttachment = attachmentName != null || attachmentContent != null;
        if (hasAttachment) {
            checkAttachment(attachmentName, attachmentContent);
        }

        List<String> headers = new List<String>();
        String messageId = newMessageId();
        headers.add('To: ' + to);
        headers.add('Subject: ' + encodeHeaderValue(subject));
        headers.add('Message-ID: ' + messageId);
        headers.add('MIME-Version: 1.0');
        String boundary = '=_jams_' + EncodingUtil.convertToHex(Crypto.generateAesKey(128)).substring(0, 32);
        if (hasAttachment) {
            headers.add('Content-Type: multipart/mixed; boundary="' + boundary + '"');
        } else {
            headers.add('Content-Type: text/plain; charset="UTF-8"');
            headers.add('Content-Transfer-Encoding: base64');
        }

        if (String.isNotBlank(inReplyTo)) {
            String parent = checkMessageIdHeader(inReplyTo, 'In-Reply-To');
            String refs = String.isNotBlank(references) ? checkReferences(references) : parent;
            headers.add('In-Reply-To: ' + parent);
            headers.add('References: ' + refs);
        }

        String bodyBase64 = EncodingUtil.base64Encode(Blob.valueOf(body));
        String message;
        if (hasAttachment) {
            message =
                String.join(headers, CRLF) +
                CRLF +
                CRLF +
                '--' +
                boundary +
                CRLF +
                'Content-Type: text/plain; charset="UTF-8"' +
                CRLF +
                'Content-Transfer-Encoding: base64' +
                CRLF +
                CRLF +
                wrap76(bodyBase64) +
                CRLF +
                '--' +
                boundary +
                CRLF +
                'Content-Type: application/pdf; name="' +
                attachmentName +
                '"' +
                CRLF +
                'Content-Disposition: attachment; filename="' +
                attachmentName +
                '"' +
                CRLF +
                'Content-Transfer-Encoding: base64' +
                CRLF +
                CRLF +
                wrap76(EncodingUtil.base64Encode(attachmentContent)) +
                CRLF +
                '--' +
                boundary +
                '--' +
                CRLF;
        } else {
            message = String.join(headers, CRLF) + CRLF + CRLF + wrap76(bodyBase64) + CRLF;
        }

        Result result = new Result();
        result.raw = toBase64Url(EncodingUtil.base64Encode(Blob.valueOf(message)));
        result.messageId = messageId;
        return result;
    }

    @TestVisible
    private static String newMessageId() {
        String random = EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        return '<' + random.substring(0, 32) + '@jams.local>';
    }

    private static void checkAttachment(String name, Blob content) {
        if (String.isBlank(name) || !PDF_NAME_PATTERN.matcher(name).matches()) {
            throw new MimeException('The attachment name must be a plain file name ending in .pdf.');
        }
        if (content == null || content.size() == 0) {
            throw new MimeException('The attachment is empty.');
        }
        if (content.size() > maxAttachmentBytes) {
            throw new MimeException(
                'The attachment is larger than ' +
                    (maxAttachmentBytes >= 1024
                        ? (maxAttachmentBytes / 1024) + ' KB'
                        : maxAttachmentBytes + ' bytes') +
                    '.'
            );
        }
    }

    private static void rejectLineBreaks(String value, String label) {
        if (value.contains('\r') || value.contains('\n')) {
            throw new MimeException('The ' + label + ' must not contain line breaks.');
        }
    }

    private static String checkMessageIdHeader(String value, String label) {
        String trimmed = value.trim();
        rejectLineBreaks(trimmed, label);
        if (!trimmed.startsWith('<') || !trimmed.endsWith('>') || trimmed.contains(' ')) {
            throw new MimeException('The ' + label + ' value is not a valid message id.');
        }
        return trimmed;
    }

    private static String checkReferences(String value) {
        String trimmed = value.trim();
        rejectLineBreaks(trimmed, 'References');
        for (String part : trimmed.split(' ')) {
            if (String.isNotBlank(part)) {
                checkMessageIdHeader(part, 'References');
            }
        }
        return trimmed;
    }

    // Plain ASCII passes through; anything else becomes an RFC 2047 encoded word.
    private static String encodeHeaderValue(String value) {
        for (Integer code : value.getChars()) {
            if (code > 127) {
                return '=?UTF-8?B?' + EncodingUtil.base64Encode(Blob.valueOf(value)) + '?=';
            }
        }
        return value;
    }

    // MIME lines must stay at 76 characters or fewer.
    private static String wrap76(String value) {
        List<String> lines = new List<String>();
        Integer index = 0;
        while (index < value.length()) {
            Integer endIndex = Math.min(index + 76, value.length());
            lines.add(value.substring(index, endIndex));
            index = endIndex;
        }
        return String.join(lines, CRLF);
    }

    private static String toBase64Url(String base64) {
        return base64.replace('+', '-').replace('/', '_').replace('=', '');
    }
}

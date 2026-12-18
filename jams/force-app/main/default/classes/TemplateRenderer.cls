/**
 * Fills {{Placeholder}} values into email text.
 * Safe by design: if a placeholder has no value, or a placeholder is malformed, it throws
 * instead of producing a half-filled message. Values are inserted as plain text and are
 * never scanned again, so a value that contains "{{X}}" stays literal.
 * Pure text work: it reads and writes no records.
 */
public with sharing class TemplateRenderer {
    public class TemplateException extends Exception {
    }

    private static final Pattern TOKEN = Pattern.compile('\\{\\{\\s*([A-Za-z0-9_]+)\\s*\\}\\}');

    public static String render(String template, Map<String, String> values) {
        if (String.isBlank(template)) {
            throw new TemplateException('The template is empty.');
        }
        Matcher found = TOKEN.matcher(template);
        String result = '';
        Integer last = 0;
        Integer tokenCount = 0;
        Set<String> missing = new Set<String>();
        while (found.find()) {
            tokenCount++;
            String key = found.group(1);
            String value = values == null ? null : values.get(key);
            if (String.isBlank(value)) {
                missing.add(key);
                continue;
            }
            result += template.substring(last, found.start()) + value;
            last = found.end();
        }
        if (tokenCount != template.countMatches('{{')) {
            throw new TemplateException('The template has a malformed placeholder.');
        }
        if (!missing.isEmpty()) {
            List<String> names = new List<String>(missing);
            names.sort();
            throw new TemplateException('No value for: ' + String.join(names, ', '));
        }
        return result + template.substring(last);
    }

    // For subjects: line breaks are not allowed in an email header, so they become spaces.
    public static String renderSubject(String template, Map<String, String> values) {
        return render(template, values).replaceAll('[\\r\\n]+', ' ').trim();
    }

    // The placeholder names a template uses, for checking a template before it is saved.
    public static Set<String> tokensIn(String template) {
        Set<String> names = new Set<String>();
        if (String.isBlank(template)) {
            return names;
        }
        Matcher found = TOKEN.matcher(template);
        while (found.find()) {
            names.add(found.group(1));
        }
        return names;
    }
}

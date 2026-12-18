/**
 * Shared helpers for the India job feeds (Jooble, JSearch): the relevance check, the city mapping
 * and the save step. Openings are saved as Verification Pending with the feed's own link and a
 * credit line. Duplicates (same company, title and city) are skipped. It sends no email and applies
 * to nothing. Callouts must happen before calling save(), because a callout cannot follow a save.
 */
public with sharing class FeedOpeningSaver {
    private static final List<String> TITLE_WORDS = new List<String>{ 'salesforce', 'sfdc', 'apex', 'lwc' };
    private static final List<String> SNIPPET_WORDS = new List<String>{ 'apex', 'lwc', 'sfdc' };

    public class Summary {
        public Boolean fetched = false;
        public Integer matched = 0;
        public Integer created = 0;
        public Integer duplicates = 0;
        public Integer invalid = 0;
        public Integer failed = 0;
        public Integer companiesCreated = 0;
        public String message;
    }

    public class Candidate {
        public String company;
        public String title;
        public String url;
        public String location;
        public String listedLocation;
        public String contract;
        public String snippet;
        public Decimal experienceMin;
        public String key;
    }

    /** True when the job has a title, a company and an https link. */
    public static Boolean isComplete(Candidate c) {
        return c.title != null &&
            c.company != null &&
            c.url != null &&
            Pattern.matches('^https://[^\\s]+$', c.url);
    }

    /** A title match, or Apex/LWC/SFDC in the text. A passing mention of "Salesforce" in the text is not enough. */
    public static Boolean isRelevant(Candidate c) {
        String titleLower = c.title == null ? '' : c.title.toLowerCase();
        for (String word : TITLE_WORDS) {
            if (titleLower.contains(word)) {
                return true;
            }
        }
        String snippetLower = c.snippet == null ? '' : c.snippet.toLowerCase();
        for (String word : SNIPPET_WORDS) {
            if (snippetLower.contains(word)) {
                return true;
            }
        }
        return false;
    }

    public static String mapLocation(String place) {
        String lower = place == null ? '' : place.toLowerCase();
        if (lower.contains('remote') || lower.contains('work from home') || lower.contains('wfh')) {
            return 'Remote';
        }
        if (lower.contains('pune')) {
            return 'Pune';
        }
        if (lower.contains('hyderabad')) {
            return 'Hyderabad';
        }
        if (lower.contains('bengaluru') || lower.contains('bangalore')) {
            return 'Bengaluru';
        }
        if (lower.contains('noida')) {
            return 'Noida';
        }
        if (lower.contains('gurugram') || lower.contains('gurgaon')) {
            return 'Gurugram';
        }
        return 'Other';
    }

    /**
     * Saves new openings. "source" is the Source picklist value; "credit" is the first line of the
     * description, e.g. "Source: Jooble (https://in.jooble.org)".
     */
    public static void save(List<Candidate> candidates, String source, String credit, Summary s) {
        if (candidates == null || candidates.isEmpty()) {
            return;
        }
        Set<String> keys = new Set<String>();
        for (Candidate c : candidates) {
            c.key = DuplicateKeyBuilder.forOpening(c.company, c.title, c.location);
            keys.add(c.key);
        }
        Set<String> known = new Set<String>();
        for (Job_Opening__c existing : [
            SELECT Duplicate_Key__c
            FROM Job_Opening__c
            WHERE Duplicate_Key__c IN :keys
            WITH USER_MODE
        ]) {
            known.add(existing.Duplicate_Key__c);
        }
        List<Candidate> fresh = new List<Candidate>();
        for (Candidate c : candidates) {
            if (known.contains(c.key)) {
                s.duplicates++;
            } else {
                known.add(c.key);
                fresh.add(c);
            }
        }
        if (fresh.isEmpty()) {
            return;
        }

        Map<String, String> displayByLower = new Map<String, String>();
        for (Candidate c : fresh) {
            if (!displayByLower.containsKey(c.company.toLowerCase())) {
                displayByLower.put(c.company.toLowerCase(), c.company);
            }
        }
        Map<String, Id> companyIds = new Map<String, Id>();
        for (Company__c existing : [
            SELECT Id, Name
            FROM Company__c
            WHERE Name IN :displayByLower.values()
            WITH USER_MODE
        ]) {
            companyIds.put(existing.Name.toLowerCase(), existing.Id);
        }
        List<Company__c> newCompanies = new List<Company__c>();
        for (String lower : displayByLower.keySet()) {
            if (!companyIds.containsKey(lower)) {
                newCompanies.add(new Company__c(Name = displayByLower.get(lower)));
            }
        }
        if (!newCompanies.isEmpty()) {
            for (Database.SaveResult saved : Database.insert(newCompanies, false, AccessLevel.USER_MODE)) {
                if (saved.isSuccess()) {
                    s.companiesCreated++;
                }
            }
            for (Company__c company : newCompanies) {
                if (company.Id != null) {
                    companyIds.put(company.Name.toLowerCase(), company.Id);
                }
            }
        }

        List<Job_Opening__c> openings = new List<Job_Opening__c>();
        for (Candidate c : fresh) {
            Id companyId = companyIds.get(c.company.toLowerCase());
            if (companyId == null) {
                s.failed++;
                continue;
            }
            String description =
                credit +
                ' Open the job link to read the original listing and apply there.' +
                '\nType: ' +
                (c.contract == null ? 'not stated' : c.contract);
            if (c.location == 'Other' && String.isNotBlank(c.listedLocation)) {
                description += '\nLocation (as listed): ' + c.listedLocation;
            }
            if (c.snippet != null) {
                description += '\n\n' + c.snippet;
            }
            Decimal years = c.experienceMin;
            if (years != null && (years < 0 || years > 99)) {
                years = null;
            }
            openings.add(
                new Job_Opening__c(
                    Name = c.title,
                    Company__c = companyId,
                    Location__c = c.location,
                    Job_URL__c = c.url,
                    Job_Description__c = description,
                    Source__c = source,
                    Experience_Min__c = years == null ? null : years.setScale(1)
                )
            );
        }
        if (!openings.isEmpty()) {
            for (Database.SaveResult saved : Database.insert(openings, false, AccessLevel.USER_MODE)) {
                if (saved.isSuccess()) {
                    s.created++;
                } else {
                    s.failed++;
                }
            }
        }
    }

    /** True when a fetch of this feed was logged within the last "hours" hours. */
    /**
     * True when this run marker was written inside the window.
     *
     * Keyed on Correlation_Id__c (Text, filterable and indexable) rather than Message__c, which is
     * a LongTextArea and cannot appear in a SOQL WHERE clause at all. The old form paged through
     * every 'Other' log with a LIMIT and no ORDER BY and matched the prefix in Apex, so once the
     * window held more rows than the limit the marker could fall outside the page and the guard
     * failed OPEN -- refetching a metered feed, or sending a second digest.
     */
    public static Boolean fetchedWithin(String runKey, Integer hours) {
        Datetime cutoff = Datetime.now().addHours(-hours);
        return [
                SELECT COUNT()
                FROM Integration_Log__c
                WHERE Correlation_Id__c = :runKey AND CreatedDate > :cutoff
                WITH USER_MODE
            ] > 0;
    }

    public static void log(String level, String message) {
        log(level, message, null);
    }

    // Adzuna's API accepts its credentials only as query parameters, so a callout exception
    // message can echo the whole URL. Everything this class writes is scrubbed first, and every
    // feed log now goes through here.
    private static final Pattern SECRET_IN_TEXT = Pattern.compile(
        '(?i)(app_key|app_id|api[-_]?key|access_token|refresh_token|client_secret|x-rapidapi-key)=[^&\\s\'"]*'
    );

    public static String redact(String text) {
        return text == null ? null : SECRET_IN_TEXT.matcher(text).replaceAll('$1=REDACTED');
    }

    /** Same as log(), with the arguments in the order the feed call sites read best. */
    public static void logRun(String level, String runKey, String message) {
        log(level, message, runKey);
    }

    /** runKey marks this as a run of a named feed, so fetchedWithin() can find it. */
    public static void log(String level, String message, String runKey) {
        Database.insert(
            new Integration_Log__c(
                Source__c = 'Other',
                Level__c = level,
                Message__c = redact(message).left(250),
                Correlation_Id__c = runKey
            ),
            false,
            AccessLevel.USER_MODE
        );
    }

    public static String text(Object value, Integer max) {
        if (value == null) {
            return null;
        }
        String t = String.valueOf(value).trim();
        return t == '' ? null : t.left(max);
    }

    public static String plain(String html) {
        if (html == null) {
            return null;
        }
        String t = html.replaceAll('<[^>]+>', ' ')
            .replace('&amp;', '&')
            .replace('&nbsp;', ' ')
            .replace('&lt;', '<')
            .replace('&gt;', '>')
            .replace('&#39;', '\'')
            .replace('&quot;', '"');
        t = t.replaceAll('\\s+', ' ').trim();
        return t == '' ? null : t;
    }
}

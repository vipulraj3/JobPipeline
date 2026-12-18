/**
 * Fetches Salesforce-related remote jobs from Remotive's free public API and saves them as openings
 * (Verification Pending, Source = Remotive). It sends no email and applies to nothing.
 *
 * Remotive's rules, followed here: credit Remotive and link back to the original listing (the Job URL is
 * Remotive's own link and the description says so), do not republish the data elsewhere, and fetch rarely.
 * Fetching is limited to once per 6 hours, however it is started.
 * Callouts first, then saving (Salesforce does not allow saving before a callout).
 */
public with sharing class RemotiveFeed {
    @TestVisible
    private static final String ENDPOINT = 'https://remotive.com/api/remote-jobs?category=software-dev&search=salesforce&limit=50';
    @TestVisible
    private static final Integer MAX_JOBS = 50;
    @TestVisible
    private static final Integer MIN_HOURS_BETWEEN_FETCHES = 6;
    @TestVisible
    private static final String LOG_PREFIX = 'Remotive fetch: ';
    // Written to Correlation_Id__c so the "already fetched?" guard can query for it directly.
    @TestVisible
    private static final String RUN_KEY = 'feedrun:remotive';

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

    @TestVisible
    private class Candidate {
        public String company;
        public String title;
        public String url;
        public String restriction;
        public String jobType;
        public String skills;
        public String description;
        public String key;
    }

    public static Summary run() {
        Summary s = new Summary();
        if (fetchedRecently()) {
            s.message =
                'Remotive was already fetched in the last ' +
                MIN_HOURS_BETWEEN_FETCHES +
                ' hours. Remotive asks for only a few fetches a day, so nothing was fetched.';
            return s;
        }

        HttpResponse res;
        try {
            res = send();
        } catch (Exception e) {
            write('Warning', LOG_PREFIX + 'could not reach Remotive (' + e.getTypeName() + ').');
            s.message = 'Could not reach Remotive. Nothing was saved.';
            return s;
        }
        if (res.getStatusCode() != 200) {
            write('Warning', LOG_PREFIX + 'Remotive answered with status ' + res.getStatusCode() + '.');
            s.message = 'Remotive answered with status ' + res.getStatusCode() + '. Nothing was saved.';
            return s;
        }
        s.fetched = true;

        List<Candidate> candidates = parse(res.getBody(), s);
        s.matched = candidates.size();
        saveAll(candidates, s);

        s.message =
            s.created +
            ' new opening(s) saved from Remotive, ' +
            s.duplicates +
            ' already known, ' +
            s.invalid +
            ' skipped. They are marked Verification Pending.';
        write('Info', LOG_PREFIX + s.message);
        return s;
    }

    @TestVisible
    private static HttpResponse send() {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(ENDPOINT);
        req.setMethod('GET');
        req.setHeader('Accept', 'application/json');
        req.setTimeout(20000);
        return new Http().send(req);
    }

    @TestVisible
    private static Boolean fetchedRecently() {
        return FeedOpeningSaver.fetchedWithin(RUN_KEY, MIN_HOURS_BETWEEN_FETCHES);
    }

    @TestVisible
    private static List<Candidate> parse(String body, Summary s) {
        List<Candidate> found = new List<Candidate>();
        Object root;
        try {
            root = JSON.deserializeUntyped(body);
        } catch (Exception e) {
            return found;
        }
        if (!(root instanceof Map<String, Object>)) {
            return found;
        }
        Object jobs = ((Map<String, Object>) root).get('jobs');
        if (!(jobs instanceof List<Object>)) {
            return found;
        }
        for (Object item : (List<Object>) jobs) {
            if (found.size() >= MAX_JOBS) {
                break;
            }
            if (!(item instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> job = (Map<String, Object>) item;
            Candidate c = new Candidate();
            c.title = text(job.get('title'), 80);
            c.company = text(job.get('company_name'), 80);
            c.url = text(job.get('url'), 255);
            c.restriction = text(job.get('candidate_required_location'), 200);
            c.jobType = text(job.get('job_type'), 50);
            List<String> tags = new List<String>();
            if (job.get('tags') instanceof List<Object>) {
                for (Object tag : (List<Object>) job.get('tags')) {
                    String t = text(tag, 40);
                    if (t != null) {
                        tags.add(t);
                    }
                }
            }
            c.skills = String.join(tags, ', ');
            String plain = plainText(
                job.get('description') == null ? null : String.valueOf(job.get('description'))
            );
            if (
                c.title == null ||
                c.company == null ||
                c.url == null ||
                !Pattern.matches('^https://[^\\s]+$', c.url)
            ) {
                s.invalid++;
                continue;
            }
            String haystack = (c.title + ' ' + c.skills + ' ' + plain).toLowerCase();
            if (!haystack.contains('salesforce')) {
                s.invalid++;
                continue;
            }
            c.description =
                'Source: Remotive (https://remotive.com). Open the job link to read the original listing and apply there.' +
                '\nWho can apply: ' +
                (c.restriction == null ? 'not stated' : c.restriction) +
                '\nType: ' +
                (c.jobType == null ? 'not stated' : c.jobType) +
                '\n\n' +
                plain.left(4000);
            found.add(c);
        }
        return found;
    }

    private static void saveAll(List<Candidate> candidates, Summary s) {
        if (candidates.isEmpty()) {
            return;
        }
        Set<String> keys = new Set<String>();
        for (Candidate c : candidates) {
            c.key = DuplicateKeyBuilder.forOpening(c.company, c.title, 'Remote');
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
            openings.add(
                new Job_Opening__c(
                    Name = c.title,
                    Company__c = companyId,
                    Location__c = 'Remote',
                    Job_URL__c = c.url,
                    Skills_Required__c = c.skills,
                    Job_Description__c = c.description,
                    Source__c = 'Remotive'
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

    private static String text(Object value, Integer max) {
        if (value == null) {
            return null;
        }
        String t = String.valueOf(value).trim();
        return t == '' ? null : t.left(max);
    }

    @TestVisible
    private static String plainText(String html) {
        if (String.isBlank(html)) {
            return '';
        }
        String t = html.left(20000);
        t = t.replaceAll('(?i)<br\\s*/?>|</p>|</li>|</h[1-6]>', '\n');
        t = t.replaceAll('<[^>]+>', ' ');
        t = t.replace('&nbsp;', ' ')
            .replace('&lt;', '<')
            .replace('&gt;', '>')
            .replace('&quot;', '"')
            .replace('&#39;', '\'')
            .replace('&amp;', '&');
        t = t.replaceAll('[ \\t]+', ' ').replaceAll(' ?\\n ?', '\n').replaceAll('\\n{3,}', '\n\n');
        return t.trim();
    }

    private static void write(String level, String message) {
        FeedOpeningSaver.log(level, message, RUN_KEY);
    }
}

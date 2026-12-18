/**
 * Fetches Salesforce jobs in India from Jooble's official REST API and saves them as openings
 * (Verification Pending, Source = Jooble). It sends no email and applies to nothing.
 *
 * Your Jooble API key lives only in the org setting "Job Feed Keys" (typed in Setup). Jooble puts the
 * key in the request path, so the request URL is never written to a log, an error message or a file.
 * Each opening carries Jooble's own link and a credit line. At most one fetch per 20 hours.
 */
public with sharing class JoobleFeed {
    @TestVisible
    private static final String BASE = 'https://in.jooble.org/api/';
    @TestVisible
    private static final Integer MAX_JOBS = 50;
    @TestVisible
    private static final Integer MIN_HOURS_BETWEEN_FETCHES = 20;
    @TestVisible
    private static final String LOG_PREFIX = 'Jooble fetch: ';
    @TestVisible
    private static final String RUN_KEY = 'feedrun:jooble';
    @TestVisible
    private static final String SOURCE = 'Jooble';
    private static final String CREDIT = 'Source: Jooble (https://in.jooble.org).';

    public static FeedOpeningSaver.Summary run() {
        FeedOpeningSaver.Summary s = new FeedOpeningSaver.Summary();
        String key = JamsCredentials.joobleKey();
        if (String.isBlank(key)) {
            s.message = 'The Jooble key is not set yet. Enter it on the JAMS Credential record named Default. Nothing was fetched.';
            return s;
        }
        if (FeedOpeningSaver.fetchedWithin(RUN_KEY, MIN_HOURS_BETWEEN_FETCHES)) {
            s.message =
                'Jooble was already fetched in the last ' +
                MIN_HOURS_BETWEEN_FETCHES +
                ' hours. Nothing was fetched.';
            return s;
        }

        HttpResponse res;
        try {
            res = send(key.trim());
        } catch (Exception e) {
            FeedOpeningSaver.logRun(
                'Warning',
                RUN_KEY,
                LOG_PREFIX + 'could not reach Jooble (' + e.getTypeName() + ').'
            );
            s.message = 'Could not reach Jooble. Nothing was saved.';
            return s;
        }
        Integer code = res.getStatusCode();
        if (code != 200) {
            String advice = (code == 401 ||
                code == 403 ||
                code == 404)
                ? ' Check the Jooble key in Setup.'
                : '';
            FeedOpeningSaver.logRun(
                'Warning',
                RUN_KEY,
                LOG_PREFIX + 'Jooble answered with status ' + code + '.' + advice
            );
            s.message = 'Jooble answered with status ' + code + '.' + advice + ' Nothing was saved.';
            return s;
        }
        s.fetched = true;

        List<FeedOpeningSaver.Candidate> candidates = parse(res.getBody(), s);
        s.matched = candidates.size();
        FeedOpeningSaver.save(candidates, SOURCE, CREDIT, s);

        s.message =
            s.created +
            ' new opening(s) saved from Jooble, ' +
            s.duplicates +
            ' already known, ' +
            s.invalid +
            ' skipped. They are marked Verification Pending.';
        FeedOpeningSaver.logRun('Info', RUN_KEY, LOG_PREFIX + s.message);
        return s;
    }

    @TestVisible
    private static HttpResponse send(String key) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(BASE + EncodingUtil.urlEncode(key, 'UTF-8'));
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('Accept', 'application/json');
        req.setBody(
            JSON.serialize(
                new Map<String, Object>{
                    'keywords' => 'salesforce developer',
                    'location' => 'India',
                    'page' => 1,
                    'ResultOnPage' => MAX_JOBS
                }
            )
        );
        req.setTimeout(20000);
        return new Http().send(req);
    }

    @TestVisible
    private static List<FeedOpeningSaver.Candidate> parse(String body, FeedOpeningSaver.Summary s) {
        List<FeedOpeningSaver.Candidate> found = new List<FeedOpeningSaver.Candidate>();
        Object root;
        try {
            root = JSON.deserializeUntyped(body);
        } catch (Exception e) {
            return found;
        }
        if (
            !(root instanceof Map<String, Object>) ||
            !(((Map<String, Object>) root).get('jobs') instanceof List<Object>)
        ) {
            return found;
        }
        for (Object item : (List<Object>) ((Map<String, Object>) root).get('jobs')) {
            if (found.size() >= MAX_JOBS) {
                break;
            }
            if (!(item instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> job = (Map<String, Object>) item;
            FeedOpeningSaver.Candidate c = new FeedOpeningSaver.Candidate();
            c.title = FeedOpeningSaver.plain(FeedOpeningSaver.text(job.get('title'), 200));
            c.title = c.title == null ? null : c.title.left(80);
            c.company = FeedOpeningSaver.text(job.get('company'), 80);
            c.url = FeedOpeningSaver.text(job.get('link'), 255);
            c.snippet = FeedOpeningSaver.plain(FeedOpeningSaver.text(job.get('snippet'), 2000));
            c.contract = FeedOpeningSaver.text(job.get('type'), 40);
            String place = FeedOpeningSaver.text(job.get('location'), 200);
            c.listedLocation = place;
            c.location = FeedOpeningSaver.mapLocation(place);
            if (!FeedOpeningSaver.isComplete(c) || !FeedOpeningSaver.isRelevant(c)) {
                s.invalid++;
                continue;
            }
            found.add(c);
        }
        return found;
    }
}

/**
 * Extra read-only data for the home dashboard: best-matching openings, where openings came from,
 * new openings this week and upcoming interviews. Every query runs in user mode.
 */
public with sharing class DashboardInsightsController {
    @TestVisible
    private static final Integer TOP_MATCHES = 6;
    @TestVisible
    private static final Integer SOURCE_DAYS = 30;
    private static final List<String> REVIEWABLE = new List<String>{
        'Verification Pending',
        'Open',
        'Shortlisted'
    };

    public class Match {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String title;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public String location;
        @AuraEnabled
        public String source;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Integer score;
        @AuraEnabled
        public String url;
    }

    public class SourceCount {
        @AuraEnabled
        public String source;
        @AuraEnabled
        public Integer total;
    }

    public class UpcomingInterview {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String round;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public Datetime scheduledAt;
    }

    public class Insights {
        @AuraEnabled
        public List<Match> topMatches = new List<Match>();
        @AuraEnabled
        public List<SourceCount> sources = new List<SourceCount>();
        @AuraEnabled
        public Integer newOpenings7Days = 0;
        @AuraEnabled
        public Integer openingsTotal = 0;
        @AuraEnabled
        public Integer strongMatches = 0;
        @AuraEnabled
        public List<UpcomingInterview> interviews = new List<UpcomingInterview>();
    }

    @AuraEnabled(cacheable=true)
    public static Insights getInsights() {
        Insights result = new Insights();
        Date today = Date.today();
        Date weekAgo = today.addDays(-7);
        Date sourceSince = today.addDays(-SOURCE_DAYS);
        Integer topLimit = TOP_MATCHES;

        for (Job_Opening__c o : [
            SELECT Id, Name, Company__r.Name, Location__c, Source__c, Status__c, Match_Score__c, Job_URL__c
            FROM Job_Opening__c
            WHERE Status__c IN :REVIEWABLE AND Match_Score__c != NULL
            WITH USER_MODE
            ORDER BY Match_Score__c DESC, CreatedDate DESC
            LIMIT :topLimit
        ]) {
            Match m = new Match();
            m.id = o.Id;
            m.title = o.Name;
            m.company = o.Company__r == null ? null : o.Company__r.Name;
            m.location = o.Location__c;
            m.source = o.Source__c;
            m.status = o.Status__c;
            m.score = o.Match_Score__c.intValue();
            m.url = o.Job_URL__c;
            result.topMatches.add(m);
        }

        for (AggregateResult row : [
            SELECT Source__c src, COUNT(Id) cnt
            FROM Job_Opening__c
            WHERE Date_Discovered__c >= :sourceSince
            WITH USER_MODE
            GROUP BY Source__c
            ORDER BY COUNT(Id) DESC
        ]) {
            SourceCount s = new SourceCount();
            s.source = row.get('src') == null ? 'Not set' : (String) row.get('src');
            s.total = (Integer) row.get('cnt');
            result.sources.add(s);
        }

        result.newOpenings7Days = [
            SELECT COUNT()
            FROM Job_Opening__c
            WHERE Date_Discovered__c >= :weekAgo
            WITH USER_MODE
        ];
        result.openingsTotal = [SELECT COUNT() FROM Job_Opening__c WITH USER_MODE];
        result.strongMatches = [
            SELECT COUNT()
            FROM Job_Opening__c
            WHERE Status__c IN :REVIEWABLE AND Match_Score__c >= 70
            WITH USER_MODE
        ];

        Datetime now = Datetime.now();
        for (Interview__c i : [
            SELECT Id, Round__c, Scheduled_At__c, Job_Application__r.Company__r.Name
            FROM Interview__c
            WHERE Scheduled_At__c >= :now AND Status__c IN ('Scheduled', 'Rescheduled')
            WITH USER_MODE
            ORDER BY Scheduled_At__c ASC
            LIMIT 3
        ]) {
            UpcomingInterview u = new UpcomingInterview();
            u.id = i.Id;
            u.round = i.Round__c;
            u.scheduledAt = i.Scheduled_At__c;
            u.company = i.Job_Application__r == null ||
                i.Job_Application__r.Company__r == null
                ? null
                : i.Job_Application__r.Company__r.Name;
            result.interviews.add(u);
        }
        return result;
    }
}

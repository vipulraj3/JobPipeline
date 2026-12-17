// JAMS Phase 21: creates a small, clearly labelled set of dummy records in jams-dev.
// Every record name starts with "ZZ JAMS Demo" and every email uses example.com.
// It sends nothing, calls no outside service and schedules nothing.
// Run:     sf apex run --file scripts/apex/jams-demo-seed.apex -o jams-dev | grep JAMSDEMO
// Undo:    sf apex run --file scripts/apex/jams-demo-cleanup.apex -o jams-dev | grep JAMSDEMO

void say(String text) { System.debug(LoggingLevel.ERROR, 'JAMSDEMO ' + text); }

if ([SELECT COUNT() FROM Company__c WHERE Name LIKE 'ZZ JAMS Demo%'] > 0) {
    say('Demo data already exists. Run the cleanup script first, then seed again.');
    return;
}

Company__c company = new Company__c(Name = 'ZZ JAMS Demo Company');
insert company;

Recruiter__c recruiter = new Recruiter__c(
    Name = 'ZZ JAMS Demo Recruiter', Company__c = company.Id, Email__c = 'demo.recruiter@example.com',
    Email_Verified__c = true, Email_Source__c = 'Other', Opt_Out__c = false
);
insert recruiter;

Job_Opening__c openingA = new Job_Opening__c(
    Name = 'ZZ JAMS Demo Salesforce Developer', Company__c = company.Id, Recruiter__c = recruiter.Id,
    Status__c = 'Shortlisted', Source__c = 'Other', Location__c = 'Remote',
    Experience_Min__c = 2, Experience_Max__c = 5, Date_Discovered__c = Date.today(),
    Job_URL__c = 'https://example.com/jams-demo/developer',
    Skills_Required__c = 'Apex, LWC, SOQL, Flows, Integration',
    Job_Description__c = 'Demo opening for JAMS testing. Apex, Lightning Web Components, REST integration.'
);
Job_Opening__c openingB = new Job_Opening__c(
    Name = 'ZZ JAMS Demo Salesforce Admin', Company__c = company.Id, Recruiter__c = recruiter.Id,
    Status__c = 'Shortlisted', Source__c = 'Other', Location__c = 'Pune',
    Experience_Min__c = 1, Experience_Max__c = 4, Date_Discovered__c = Date.today(),
    Job_URL__c = 'https://example.com/jams-demo/admin',
    Skills_Required__c = 'Salesforce Admin, Flows, Reports',
    Job_Description__c = 'Demo opening for JAMS testing. Admin, Flows, reports and dashboards.'
);
insert new List<Job_Opening__c>{ openingA, openingB };

// A: applied 10 days ago with automated follow-ups on, so the follow-up planner finds it due.
Job_Application__c appA = new Job_Application__c(
    Job_Opening__c = openingA.Id, Company__c = company.Id, Recruiter__c = recruiter.Id, Channel__c = 'Email',
    Status__c = 'Applied', Applied_Date__c = Date.today().addDays(-10), Automated_Follow_Up_Enabled__c = true
);
// B: applied 5 days ago; an interview and a reply are added below.
Job_Application__c appB = new Job_Application__c(
    Job_Opening__c = openingB.Id, Company__c = company.Id, Recruiter__c = recruiter.Id, Channel__c = 'Email',
    Status__c = 'Applied', Applied_Date__c = Date.today().addDays(-5)
);
insert new List<Job_Application__c>{ appA, appB };

insert new List<Interview__c>{
    new Interview__c(Job_Application__c = appB.Id, Round__c = 'Screening', Mode__c = 'Video', Status__c = 'Completed',
        Result__c = 'Positive', Scheduled_At__c = System.now().addDays(-2), Interviewer_Name__c = 'ZZ JAMS Demo Interviewer'),
    new Interview__c(Job_Application__c = appB.Id, Round__c = 'Technical 1', Mode__c = 'Video', Status__c = 'Scheduled',
        Scheduled_At__c = System.now().addDays(2), Interviewer_Name__c = 'ZZ JAMS Demo Interviewer',
        Prep_Notes__c = 'Demo prep notes.')
};

insert new List<Communication_Log__c>{
    // A draft that waits for approval in the Ops Center. Nothing is sent.
    new Communication_Log__c(Job_Application__c = appA.Id, Direction__c = 'Outbound', Type__c = 'Initial Application',
        Status__c = 'Draft', Subject__c = 'ZZ JAMS Demo application', Body__c = 'Demo body. Not sent.',
        To_Email__c = 'demo.recruiter@example.com', Test_Mode__c = true,
        Idempotency_Key__c = 'demo:draft:' + appA.Id),
    // Inbound replies, so the reply suggestions have something to classify.
    new Communication_Log__c(Job_Application__c = appB.Id, Direction__c = 'Inbound', Type__c = 'Reply',
        Status__c = 'Received', Subject__c = 'ZZ JAMS Demo: Interview availability',
        Body__c = 'Please share your availability for the next round.', Sent_At__c = System.now().addDays(-3),
        Test_Mode__c = true, Idempotency_Key__c = 'demo:in1:' + appB.Id),
    new Communication_Log__c(Job_Application__c = appA.Id, Direction__c = 'Inbound', Type__c = 'Reply',
        Status__c = 'Received', Subject__c = 'ZZ JAMS Demo: Update on your application',
        Body__c = 'Unfortunately we will not be moving forward.', Sent_At__c = System.now().addDays(-1),
        Test_Mode__c = true, Idempotency_Key__c = 'demo:in2:' + appA.Id),
    // An unclear send, for the "Emails to check" list.
    new Communication_Log__c(Job_Application__c = appB.Id, Direction__c = 'Outbound', Type__c = 'Note',
        Status__c = 'Needs Review', Subject__c = 'ZZ JAMS Demo unclear send', Body__c = 'Demo.',
        To_Email__c = 'demo.recruiter@example.com', Test_Mode__c = true,
        Error_Message__c = 'Demo: result unknown.', Idempotency_Key__c = 'demo:review:' + appB.Id)
};

insert new Referral__c(Name = 'ZZ JAMS Demo Referrer', Company__c = company.Id, Job_Opening__c = openingA.Id,
    Relationship__c = 'Alumni', Status__c = 'Asked', Date_Asked__c = Date.today().addDays(-2), Notes__c = 'Demo referral.');

insert new List<Integration_Log__c>{
    new Integration_Log__c(Source__c = 'Other', Level__c = 'Warning', Message__c = 'ZZ JAMS Demo warning'),
    RetryService.failureLog('Other', 'ZZ JAMS Demo feed failure', RetryService.feedKey('remotive'), 0)
};

say('Seeded: 1 company, 1 recruiter, 2 openings, 2 applications, 2 interviews, 4 email logs, 1 referral, 2 integration logs.');

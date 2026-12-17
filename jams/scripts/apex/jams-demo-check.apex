// JAMS Phase 21: checks the dummy records against each phase and prints PASS / FAIL / INFO lines.
// Run after the seed script:
//   sf apex run --file scripts/apex/jams-demo-check.apex -o jams-dev | grep JAMSCHECK
// It reads data and calls the same Apex the screens use. The follow-up planner step may create a
// DRAFT follow-up for the demo application. Nothing is ever sent or approved.

void check(String area, Boolean ok, String detail) {
    System.debug(LoggingLevel.ERROR, 'JAMSCHECK ' + (ok ? 'PASS' : 'FAIL') + ' | ' + area + ' | ' + detail);
}
void info(String area, String detail) {
    System.debug(LoggingLevel.ERROR, 'JAMSCHECK INFO | ' + area + ' | ' + detail);
}

List<Company__c> companies = [SELECT Id FROM Company__c WHERE Name = 'ZZ JAMS Demo Company' LIMIT 1];
if (companies.isEmpty()) {
    info('Setup', 'No demo data found. Run jams-demo-seed.apex first.');
    return;
}
Id companyId = companies[0].Id;

// Settings: safe defaults must still be in place.
check('Settings', JamsSettings.testMode(), 'Test mode is ' + (JamsSettings.testMode() ? 'ON' : 'OFF'));
check('Settings', !JamsSettings.automationEnabled(), 'Automation is ' + (JamsSettings.automationEnabled() ? 'ON' : 'OFF'));

// Openings: duplicate key and score are filled by the opening trigger.
List<Job_Opening__c> openings = [
    SELECT Name, Duplicate_Key__c, Match_Score__c FROM Job_Opening__c WHERE Company__c = :companyId ORDER BY Name
];
check('Openings', openings.size() == 2, openings.size() + ' demo openings');
for (Job_Opening__c o : openings) {
    check('Openings', String.isNotBlank(o.Duplicate_Key__c), o.Name + ' has a duplicate key');
    check('Scoring', o.Match_Score__c != null, o.Name + ' score = ' + o.Match_Score__c);
}

Job_Application__c appA = [
    SELECT Id, Status__c, Next_Follow_Up_Date__c, Follow_Up_Count__c, Duplicate_Key__c
    FROM Job_Application__c WHERE Company__c = :companyId AND Job_Opening__r.Name = 'ZZ JAMS Demo Salesforce Developer' LIMIT 1
];
Job_Application__c appB = [
    SELECT Id, Status__c, Next_Follow_Up_Date__c
    FROM Job_Application__c WHERE Company__c = :companyId AND Job_Opening__r.Name = 'ZZ JAMS Demo Salesforce Admin' LIMIT 1
];

// Applications and lifecycle.
check('Applications', String.isNotBlank(appA.Duplicate_Key__c), 'Application A has a duplicate key');
check('Lifecycle', appA.Next_Follow_Up_Date__c != null, 'Application A next follow-up = ' + appA.Next_Follow_Up_Date__c);

// Interviews: the trigger moves B to Interview, which also stops its follow-ups.
check('Interview trigger', appB.Status__c == 'Interview', 'Application B status = ' + appB.Status__c);
check('Lifecycle', appB.Next_Follow_Up_Date__c == null, 'Application B follow-ups stopped (next = ' + appB.Next_Follow_Up_Date__c + ')');

InterviewTimelineController.Timeline timeline = InterviewTimelineController.getTimeline(appB.Id);
check('Interview timeline', timeline.total == 2 && timeline.completed == 1,
    timeline.completed + ' of ' + timeline.total + ' rounds done');

InterviewPanelController.Summary panel = InterviewPanelController.getSummary();
check('Interview panel', panel.interviewsThisWeek >= 1, 'Interviews in next 7 days = ' + panel.interviewsThisWeek);
check('Interview panel', panel.referralsOpen >= 1, 'Open referrals = ' + panel.referralsOpen);

// Referrals.
Boolean onBoard = false;
for (ReferralBoardController.Card c : ReferralBoardController.getBoard().cards) {
    if (c.name == 'ZZ JAMS Demo Referrer') { onBoard = true; }
}
check('Referral board', onBoard, 'Demo referral is on the board');

// Pipeline board and dashboard summary.
Boolean onPipeline = false;
for (PipelineController.Card c : PipelineController.getBoard().cards) {
    if (c.id == appA.Id) { onPipeline = true; }
}
check('Pipeline board', onPipeline, 'Application A is on the pipeline board');
DashboardController.Summary dash = DashboardController.getSummary();
// "Active" on the home dashboard means Applied or Follow-up Due, so B (Interview) is not counted.
check('Home dashboard', dash.activeApplications >= 1, 'Active (Applied or Follow-up Due) applications = ' + dash.activeApplications);

// Reply suggestions (Phase 19).
for (Communication_Log__c log : [
    SELECT Subject__c, Suggested_Category__c, Suggestion_Status__c FROM Communication_Log__c
    WHERE Job_Application__r.Company__c = :companyId AND Direction__c = 'Inbound' ORDER BY Subject__c
]) {
    String expected = log.Subject__c.contains('availability') ? 'Interview invite' : 'Rejection';
    check('Reply suggestions', log.Suggested_Category__c == expected && log.Suggestion_Status__c == 'New',
        '"' + log.Subject__c + '" -> ' + log.Suggested_Category__c);
}

// Email composer and drafts (no sending).
EmailComposer.Preview preview = EmailComposer.preview(appA.Id, 'Initial Application');
if (preview.ready) {
    check('Email composer', preview.recipient == 'demo.recruiter@example.com', 'Preview ready for ' + preview.recipient);
} else {
    info('Email composer', 'Preview not ready: ' + preview.problem + ' (an active Initial Application template is needed)');
}

// Follow-up planner: A is due, so a Follow-up 1 DRAFT should appear. Nothing is sent.
FollowUpPlanner.Summary plan = FollowUpPlanner.run();
Integer followDrafts = [
    SELECT COUNT() FROM Communication_Log__c
    WHERE Job_Application__c = :appA.Id AND Type__c = 'Follow-up 1' AND Status__c = 'Draft'
];
if (followDrafts > 0) {
    check('Follow-up planner', true, 'Follow-up 1 draft created for application A (due ' + plan.due + ')');
} else {
    info('Follow-up planner', 'No draft made: due=' + plan.due + ', skipped=' + plan.skipped + ', problems=' + plan.problems
        + ' (an active Follow-up 1 template is needed)');
}

// Ops Center (Phase 20).
OpsCenterController.Overview ops = OpsCenterController.getOverview();
check('Ops Center', ops.draftsWaiting >= 1, 'Drafts waiting = ' + ops.draftsWaiting);
check('Ops Center', ops.needsReview >= 1, 'Needs review = ' + ops.needsReview);
check('Ops Center', ops.retriesPending >= 1, 'Retries pending = ' + ops.retriesPending);
check('Ops Center', ops.warningsLast24h >= 1, 'Warnings (24h) = ' + ops.warningsLast24h);
RetryService.RunResult retry = RetryService.runDue();
check('Retries', retry.queued == 0, 'With automation off: ' + retry.message);

// Reports and dashboard (Phase 18).
Integer reports = [SELECT COUNT() FROM Report WHERE DeveloperName LIKE 'JAMS_%'];
Integer dashboards = [SELECT COUNT() FROM Dashboard WHERE DeveloperName = 'JAMS_Overview'];
check('Reports', reports >= 8, reports + ' JAMS reports');
check('Dashboard', dashboards == 1, dashboards + ' JAMS Overview dashboard');

// Nothing was sent by any of this.
Integer sentDemo = [
    SELECT COUNT() FROM Communication_Log__c
    WHERE Job_Application__r.Company__c = :companyId AND Direction__c = 'Outbound' AND Status__c IN ('Approved', 'Sent')
];
check('Safety', sentDemo == 0, sentDemo + ' demo emails approved or sent');

info('Done', 'Compare the PASS / FAIL lines. INFO lines need a template or a manual step, not a fix.');

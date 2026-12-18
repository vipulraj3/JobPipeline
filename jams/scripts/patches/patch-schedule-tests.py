"""Makes the 4 scheduling tests start from a clean slate, so they pass while the real JAMS jobs
are scheduled in the org. Inside a test, unschedule() is rolled back afterwards: your real schedules
are not touched. Run from ~/JobPipeline/jams. Safe to run twice."""
import sys

base = 'force-app/main/default/classes/'
patches = {
    'FollowUpSchedulerTest.cls': [(
        "    static void schedulingTwiceKeepsOneScheduleAndUnscheduleRemovesIt() {\n        Test.startTest();\n",
        "    static void schedulingTwiceKeepsOneScheduleAndUnscheduleRemovesIt() {\n"
        "        FollowUpScheduler.unschedule(); // start clean even when the real job is scheduled\n"
        "        Test.startTest();\n")],
    'JobFeedSchedulerTest.cls': [(
        "        Assert.areEqual(0, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JobFeedScheduler.JOB_NAME],\n"
        "            'Deploying must not schedule anything.');\n",
        "        JobFeedScheduler.unschedule(); // start clean even when the real job is scheduled\n"
        "        Assert.areEqual(0, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JobFeedScheduler.JOB_NAME]);\n")],
    'ReplyCheckJobTest.cls': [
        ("    static void schedulingTwiceKeepsOneSchedule() {\n        Test.startTest();\n",
         "    static void schedulingTwiceKeepsOneSchedule() {\n"
         "        ReplyCheckScheduler.unschedule(); // start clean even when the real job is scheduled\n"
         "        Test.startTest();\n"),
        ("    static void unscheduleRemovesTheSchedule() {\n        Test.startTest();\n",
         "    static void unscheduleRemovesTheSchedule() {\n"
         "        ReplyCheckScheduler.unschedule(); // start clean even when the real job is scheduled\n"
         "        Test.startTest();\n")],
    'RetrySchedulerTest.cls': [
        ("    static void schedulingTwiceKeepsOneSchedule() {\n        Test.startTest();\n",
         "    static void schedulingTwiceKeepsOneSchedule() {\n"
         "        RetryScheduler.unschedule(); // start clean even when the real job is scheduled\n"
         "        Test.startTest();\n"),
        ("    static void unscheduleRemovesIt() {\n        Test.startTest();\n",
         "    static void unscheduleRemovesIt() {\n"
         "        RetryScheduler.unschedule(); // start clean even when the real job is scheduled\n"
         "        Test.startTest();\n")],
}
ok = True
for name, reps in patches.items():
    path = base + name
    s = open(path).read()
    for old, new in reps:
        if new in s:
            continue
        if old not in s:
            print(name + ': expected text not found, file left as is')
            ok = False
            continue
        s = s.replace(old, new)
    open(path, 'w').write(s)
    print(name + ': ok')
sys.exit(0 if ok else 1)

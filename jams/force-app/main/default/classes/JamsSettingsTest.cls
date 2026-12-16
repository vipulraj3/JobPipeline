@IsTest
private class JamsSettingsTest {

    @IsTest
    static void missingRecordFallsBackToSafeDefaults() {
        JamsSettings.simulateMissingRecord = true;
        Assert.isFalse(JamsSettings.automationEnabled(), 'Automation must default to off');
        Assert.isTrue(JamsSettings.testMode(), 'Test mode must default to on');
        Assert.areEqual(20, JamsSettings.dailySendCap());
        Assert.areEqual(5, JamsSettings.firstFollowUpBusinessDays());
        Assert.areEqual(7, JamsSettings.finalFollowUpCalendarDays());
        Assert.areEqual(2, JamsSettings.maxFollowUps());
    }

    @IsTest
    static void blankNumbersFallBackWhenTheRecordExists() {
        JamsSettings.testOverride = new JAMS_Setting__mdt();
        Assert.isFalse(JamsSettings.automationEnabled(), 'Automation must default to off');
        Assert.areEqual(20, JamsSettings.dailySendCap());
        Assert.areEqual(5, JamsSettings.firstFollowUpBusinessDays());
        Assert.areEqual(7, JamsSettings.finalFollowUpCalendarDays());
        Assert.areEqual(2, JamsSettings.maxFollowUps());
    }

    @IsTest
    static void valuesAreReadFromTheRecord() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(
            Automation_Enabled__c = true,
            Test_Mode__c = false,
            Daily_Send_Cap__c = 3,
            First_Follow_Up_Business_Days__c = 4,
            Final_Follow_Up_Calendar_Days__c = 9,
            Max_Follow_Ups__c = 1
        );
        Assert.isTrue(JamsSettings.automationEnabled());
        Assert.isFalse(JamsSettings.testMode(), 'An explicit false turns test mode off');
        Assert.areEqual(3, JamsSettings.dailySendCap());
        Assert.areEqual(4, JamsSettings.firstFollowUpBusinessDays());
        Assert.areEqual(9, JamsSettings.finalFollowUpCalendarDays());
        Assert.areEqual(1, JamsSettings.maxFollowUps());
    }

    @IsTest
    static void testModeOnWhenRecordSaysSo() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Test_Mode__c = true);
        Assert.isTrue(JamsSettings.testMode());
    }
}

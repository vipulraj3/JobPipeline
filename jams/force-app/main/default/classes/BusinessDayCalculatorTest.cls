@IsTest
private class BusinessDayCalculatorTest {

    // 2026-12-18 is a Friday.
    @IsTest
    static void weekendDetection() {
        Assert.isFalse(BusinessDayCalculator.isWeekend(Date.newInstance(2026, 12, 18)), 'Friday');
        Assert.isTrue(BusinessDayCalculator.isWeekend(Date.newInstance(2026, 12, 19)), 'Saturday');
        Assert.isTrue(BusinessDayCalculator.isWeekend(Date.newInstance(2026, 12, 20)), 'Sunday');
        Assert.isFalse(BusinessDayCalculator.isWeekend(Date.newInstance(2026, 12, 21)), 'Monday');
    }

    @IsTest
    static void fridayPlusOneIsMonday() {
        Assert.areEqual(
            Date.newInstance(2026, 12, 21),
            BusinessDayCalculator.addBusinessDays(Date.newInstance(2026, 12, 18), 1)
        );
    }

    @IsTest
    static void fridayPlusFiveSkipsTheWeekend() {
        Assert.areEqual(
            Date.newInstance(2026, 12, 25),
            BusinessDayCalculator.addBusinessDays(Date.newInstance(2026, 12, 18), 5)
        );
    }

    @IsTest
    static void zeroDaysReturnsStart() {
        Date start = Date.newInstance(2026, 12, 19);
        Assert.areEqual(start, BusinessDayCalculator.addBusinessDays(start, 0));
    }
}

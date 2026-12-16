/**
 * Weekend-aware date maths. Public holidays are not considered.
 */
public with sharing class BusinessDayCalculator {

    public static Date addBusinessDays(Date start, Integer days) {
        Date result = start;
        Integer remaining = days;
        while (remaining > 0) {
            result = result.addDays(1);
            if (!isWeekend(result)) {
                remaining--;
            }
        }
        return result;
    }

    public static Boolean isWeekend(Date value) {
        // 1900-01-07 was a Sunday: 0 = Sunday ... 6 = Saturday.
        Integer dayOfWeek = Math.mod(Date.newInstance(1900, 1, 7).daysBetween(value), 7);
        return dayOfWeek == 0 || dayOfWeek == 6;
    }
}

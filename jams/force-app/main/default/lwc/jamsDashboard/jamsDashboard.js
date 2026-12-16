import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getSummary from '@salesforce/apex/DashboardController.getSummary';

export default class JamsDashboard extends LightningElement {
    summary;
    error;
    wiredResult;

    @wire(getSummary)
    wiredSummary(result) {
        this.wiredResult = result;
        const { data, error } = result;
        if (data) {
            this.summary = data;
            this.error = undefined;
        } else if (error) {
            this.error = error;
            this.summary = undefined;
        }
    }

    get tiles() {
        const s = this.summary;
        return [
            this.tile('verify', 'To verify', s.pendingVerification, 'Openings awaiting your check', false),
            this.tile('drafts', 'Drafts to review', s.draftsToReview, 'Applications not yet sent', false),
            this.tile('active', 'Active applications', s.activeApplications, 'Applied or follow-up due', false),
            this.tile('due', 'Follow-ups due', s.followUpsDue, 'Due today or overdue', s.followUpsDue > 0),
            this.tile('week', 'Due this week', s.followUpsThisWeek, 'Next 7 days', false),
            this.tile('replies', 'Replies (7 days)', s.repliesLast7Days, 'Recent responses', false),
            this.tile('short', 'Shortlisted', s.shortlisted, 'Openings worth applying to', false)
        ];
    }

    tile(key, label, value, hint, alert) {
        return {
            key,
            label,
            value,
            hint,
            valueClass: alert
                ? 'slds-text-heading_large slds-text-color_error'
                : 'slds-text-heading_large'
        };
    }

    get statusRows() {
        const rows = this.summary.statusCounts;
        const max = Math.max(1, ...rows.map((row) => row.total));
        return rows.map((row) => ({
            status: row.status,
            total: row.total,
            barStyle: `width: ${Math.round((row.total / max) * 100)}%`
        }));
    }

    get modeText() {
        const automation = this.summary.automationEnabled ? 'ON' : 'OFF';
        const test = this.summary.testMode ? 'ON' : 'OFF';
        return `Automation ${automation} · Test mode ${test}`;
    }

    // Warn visibly when automation is on and test mode is off: real emails can go out.
    get modeClass() {
        const live = this.summary.automationEnabled && !this.summary.testMode;
        return live
            ? 'slds-box slds-box_x-small slds-theme_warning'
            : 'slds-box slds-box_x-small slds-theme_shade';
    }

    get errorMessage() {
        return (this.error && this.error.body && this.error.body.message) || 'Unable to load the dashboard.';
    }

    handleRefresh() {
        return refreshApex(this.wiredResult);
    }
}

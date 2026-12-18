import { LightningElement } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import getUpcoming from "@salesforce/apex/InterviewPanelController.getUpcoming";
import getSummary from "@salesforce/apex/InterviewPanelController.getSummary";

const MODE_ICONS = {
    Phone: "utility:call",
    Video: "utility:video",
    Onsite: "utility:location"
};

export default class JamsInterviewPanel extends NavigationMixin(LightningElement) {
    summary;
    items = [];
    loaded = false;
    error;

    connectedCallback() {
        this.load();
    }

    load() {
        this.loaded = false;
        this.error = undefined;
        return Promise.all([getSummary(), getUpcoming()])
            .then(([summary, items]) => {
                this.summary = summary;
                this.items = items;
            })
            .catch((error) => {
                this.error = error;
            })
            .finally(() => {
                this.loaded = true;
            });
    }

    get hasData() {
        return this.loaded && !this.error && this.summary;
    }

    get tiles() {
        const s = this.summary;
        return [
            this.tile("week", "Interviews this week", s.interviewsThisWeek, "Next 7 days", false),
            this.tile(
                "outcome",
                "Awaiting outcome",
                s.awaitingOutcome,
                "Held, result not recorded",
                s.awaitingOutcome > 0
            ),
            this.tile("refs", "Referrals open", s.referralsOpen, "Asked, agreed or submitted", false),
            this.tile("offers", "Offers", s.offers, "Applications at Offer", false)
        ];
    }

    tile(key, label, value, hint, alert) {
        return {
            key,
            label,
            value,
            hint,
            valueClass: alert ? "tile-value tile-alert" : "tile-value"
        };
    }

    get roundRows() {
        const rows = this.summary.rounds || [];
        const max = Math.max(1, ...rows.map((row) => row.total));
        return rows.map((row) => ({
            round: row.round,
            total: row.total,
            barStyle: `width: ${Math.round((row.total / max) * 100)}%`
        }));
    }

    get hasRounds() {
        return this.roundRows.length > 0;
    }

    get cards() {
        return this.items.map((item) => {
            const when = item.scheduledAt ? new Date(item.scheduledAt) : null;
            return {
                id: item.id,
                name: item.name,
                company: item.company || "No company",
                jobTitle: item.jobTitle || item.applicationName || "",
                round: item.round || "Round not set",
                interviewer: item.interviewer,
                prepPreview: item.prepPreview,
                modeLabel: item.mode || "Mode not set",
                modeIcon: MODE_ICONS[item.mode] || "utility:event",
                scheduledAt: item.scheduledAt,
                hasDate: !!when,
                day: when ? String(when.getDate()) : "–",
                month: when ? when.toLocaleString(undefined, { month: "short" }) : "",
                needsOutcome: item.needsOutcome,
                statusLabel: item.needsOutcome ? "Needs outcome" : "Scheduled",
                statusClass: item.needsOutcome
                    ? "slds-badge slds-theme_warning"
                    : "slds-badge slds-theme_info",
                cardClass: item.needsOutcome ? "card card-warn" : "card"
            };
        });
    }

    get hasCards() {
        return this.cards.length > 0;
    }

    get errorMessage() {
        return (this.error && this.error.body && this.error.body.message) || "Unable to load interviews.";
    }

    handleRefresh() {
        return this.load();
    }

    handleNew() {
        this[NavigationMixin.Navigate]({
            type: "standard__objectPage",
            attributes: { objectApiName: "Interview__c", actionName: "new" }
        });
    }

    handleOpen(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({
            type: "standard__recordPage",
            attributes: {
                recordId: event.currentTarget.dataset.id,
                objectApiName: "Interview__c",
                actionName: "view"
            }
        });
    }
}

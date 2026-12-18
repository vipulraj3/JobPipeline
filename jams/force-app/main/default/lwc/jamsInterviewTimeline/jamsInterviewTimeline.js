import { LightningElement, api } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import { encodeDefaultFieldValues } from "lightning/pageReferenceUtils";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getTimeline from "@salesforce/apex/InterviewTimelineController.getTimeline";
import recordOutcome from "@salesforce/apex/InterviewTimelineController.recordOutcome";

const RESULT_OPTIONS = [
    { label: "Positive", value: "Positive" },
    { label: "Negative", value: "Negative" }
];

export default class JamsInterviewTimeline extends NavigationMixin(LightningElement) {
    @api recordId;

    timeline;
    loaded = false;
    error;
    busy = false;
    editingId = null;
    draftResult = "";
    draftNotes = "";
    formError = "";

    connectedCallback() {
        this.load();
    }

    async load() {
        try {
            this.timeline = await getTimeline({ applicationId: this.recordId });
            this.error = undefined;
        } catch (e) {
            this.error = e;
        } finally {
            this.loaded = true;
        }
    }

    get resultOptions() {
        return RESULT_OPTIONS;
    }

    get hasError() {
        return this.loaded && !!this.error;
    }

    get hasTimeline() {
        return this.loaded && !this.error && !!this.timeline;
    }

    get isEmpty() {
        return this.timeline.items.length === 0;
    }

    get progressText() {
        const t = this.timeline;
        return t.total === 0 ? "" : `${t.completed} of ${t.total} rounds done`;
    }

    get progressStyle() {
        const t = this.timeline;
        const pct = t.total === 0 ? 0 : Math.round((t.completed / t.total) * 100);
        return `width: ${pct}%`;
    }

    get hasProgress() {
        return this.timeline.total > 0;
    }

    get steps() {
        return this.timeline.items.map((item) => {
            const open = item.status === "Scheduled" || item.status === "Rescheduled";
            let dotClass = "dot dot-scheduled";
            let stateLabel = item.status;
            let stateClass = "slds-badge slds-theme_info";
            if (item.status === "Completed") {
                dotClass = "dot dot-done";
                stateLabel = item.result && item.result !== "Pending" ? item.result : "Completed";
                stateClass =
                    item.result === "Positive"
                        ? "slds-badge slds-theme_success"
                        : item.result === "Negative"
                          ? "slds-badge slds-theme_error"
                          : "slds-badge";
            } else if (item.status === "Cancelled") {
                dotClass = "dot dot-cancelled";
                stateClass = "slds-badge";
            } else if (item.needsOutcome) {
                dotClass = "dot dot-warn";
                stateLabel = "Needs outcome";
                stateClass = "slds-badge slds-theme_warning";
            }
            return {
                ...item,
                roundLabel: item.round || "Round not set",
                dotClass,
                stateLabel,
                stateClass,
                canRecord: open,
                editing: this.editingId === item.id,
                hasMeta: !!(item.mode || item.interviewer),
                metaText: [item.mode, item.interviewer ? `with ${item.interviewer}` : ""]
                    .filter((part) => part)
                    .join(" · ")
            };
        });
    }

    get errorMessage() {
        return this.messageOf(this.error) || "Unable to load interviews.";
    }

    messageOf(e) {
        return (e && e.body && e.body.message) || (e && e.message) || "";
    }

    handleAdd() {
        this[NavigationMixin.Navigate]({
            type: "standard__objectPage",
            attributes: { objectApiName: "Interview__c", actionName: "new" },
            state: {
                defaultFieldValues: encodeDefaultFieldValues({ Job_Application__c: this.recordId })
            }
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

    handleStartOutcome(event) {
        this.editingId = event.currentTarget.dataset.id;
        this.draftResult = "";
        this.draftNotes = "";
        this.formError = "";
    }

    handleCancelOutcome() {
        this.editingId = null;
        this.formError = "";
    }

    handleResultChange(event) {
        this.draftResult = event.detail.value;
        this.formError = "";
    }

    handleNotesChange(event) {
        this.draftNotes = event.detail.value;
    }

    async handleSaveOutcome() {
        if (!this.draftResult) {
            this.formError = "Choose Positive or Negative.";
            return;
        }
        if (this.busy) {
            return;
        }
        this.busy = true;
        try {
            await recordOutcome({
                interviewId: this.editingId,
                result: this.draftResult,
                outcomeNotes: this.draftNotes
            });
            this.editingId = null;
            await this.load();
            this.dispatchEvent(
                new ShowToastEvent({
                    title: "Outcome saved",
                    message: "The interview is marked completed.",
                    variant: "success"
                })
            );
        } catch (e) {
            this.formError = this.messageOf(e) || "Could not save the outcome.";
        } finally {
            this.busy = false;
        }
    }

    handleRefresh() {
        return this.load();
    }
}

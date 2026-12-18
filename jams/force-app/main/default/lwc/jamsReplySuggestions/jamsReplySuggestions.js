import { LightningElement, api } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { notifyRecordUpdateAvailable } from "lightning/uiRecordApi";
import getSuggestions from "@salesforce/apex/ReplySuggestionController.getSuggestions";
import accept from "@salesforce/apex/ReplySuggestionController.accept";
import dismiss from "@salesforce/apex/ReplySuggestionController.dismiss";

const BADGE = {
    "Interview invite": "slds-badge slds-theme_info",
    Rejection: "slds-badge slds-theme_error",
    Offer: "slds-badge slds-theme_success",
    "Info request": "slds-badge slds-theme_warning",
    "Auto-reply": "slds-badge",
    Other: "slds-badge"
};

const HINT = {
    "Interview invite": "Add the round on the Interviews card when it is booked.",
    "Info request": "Reply to the recruiter with the details they asked for.",
    "Auto-reply": "Automatic reply. Usually nothing to do."
};

export default class JamsReplySuggestions extends LightningElement {
    @api recordId;

    items = [];
    loaded = false;
    error;
    busy = false;
    confirmingId = null;

    connectedCallback() {
        this.load();
    }

    async load() {
        try {
            this.items = await getSuggestions({ applicationId: this.recordId });
            this.error = undefined;
        } catch (e) {
            this.error = e;
        } finally {
            this.loaded = true;
        }
    }

    get hasError() {
        return this.loaded && !!this.error;
    }

    get ready() {
        return this.loaded && !this.error;
    }

    get isEmpty() {
        return this.items.length === 0;
    }

    get rows() {
        return this.items.map((item) => {
            const isNew = item.status === "New";
            return {
                ...item,
                subjectText: item.subject || "(no subject)",
                badgeClass: BADGE[item.category] || "slds-badge",
                categoryText:
                    item.confidence != null ? `${item.category} · ${item.confidence}%` : item.category,
                hint: HINT[item.category] || "",
                isNew,
                decidedText: isNew ? "" : item.status,
                confirming: this.confirmingId === item.id,
                acceptAndStatusLabel: item.suggestedApplicationStatus
                    ? `Accept and set status to ${item.suggestedApplicationStatus}`
                    : "",
                testModeNote: item.testMode ? "Test mode reply: the application status will not change." : ""
            };
        });
    }

    get errorMessage() {
        return this.messageOf(this.error) || "Unable to load reply suggestions.";
    }

    messageOf(e) {
        return (e && e.body && e.body.message) || (e && e.message) || "";
    }

    handleRefresh() {
        this.loaded = false;
        this.load();
    }

    handleAccept(event) {
        const id = event.currentTarget.dataset.id;
        const item = this.items.find((i) => i.id === id);
        if (item && item.suggestedApplicationStatus) {
            this.confirmingId = id;
            return;
        }
        this.run(() => accept({ logId: id, updateApplicationStatus: false }), "Suggestion accepted.", false);
    }

    handleAcceptWithStatus(event) {
        const id = event.currentTarget.dataset.id;
        this.run(
            () => accept({ logId: id, updateApplicationStatus: true }),
            "Suggestion accepted and status updated.",
            true
        );
    }

    handleAcceptOnly(event) {
        const id = event.currentTarget.dataset.id;
        this.run(() => accept({ logId: id, updateApplicationStatus: false }), "Suggestion accepted.", false);
    }

    handleCancel() {
        this.confirmingId = null;
    }

    handleDismiss(event) {
        const id = event.currentTarget.dataset.id;
        this.run(() => dismiss({ logId: id }), "Suggestion dismissed.", false);
    }

    async run(action, message, refreshRecord) {
        if (this.busy) {
            return;
        }
        this.busy = true;
        try {
            await action();
            this.confirmingId = null;
            this.dispatchEvent(new ShowToastEvent({ title: message, variant: "success" }));
            if (refreshRecord) {
                await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            }
            await this.load();
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({ title: "Could not save", message: this.messageOf(e), variant: "error" })
            );
        } finally {
            this.busy = false;
        }
    }
}

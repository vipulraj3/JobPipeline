import { LightningElement } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getOverview from "@salesforce/apex/OpsCenterController.getOverview";
import approveAndSendTest from "@salesforce/apex/OpsCenterController.approveAndSendTest";
import markSent from "@salesforce/apex/OpsCenterController.markSent";
import markFailed from "@salesforce/apex/OpsCenterController.markFailed";
import runRetriesNow from "@salesforce/apex/OpsCenterController.runRetriesNow";
import getGmailStatus from "@salesforce/apex/GmailConnection.getStatus";

export default class JamsOpsCenter extends NavigationMixin(LightningElement) {
    overview;
    loaded = false;
    error;
    busy = false;
    confirmingId = null;
    gmailText = "";
    gmailOk = false;

    connectedCallback() {
        this.load();
    }

    async load() {
        try {
            this.overview = await getOverview();
            this.error = undefined;
        } catch (e) {
            this.error = e;
        } finally {
            this.loaded = true;
        }
    }

    get ready() {
        return this.loaded && !this.error && !!this.overview;
    }

    get hasError() {
        return this.loaded && !!this.error;
    }

    get errorMessage() {
        return this.messageOf(this.error) || "Unable to load the Ops Center.";
    }

    get modeText() {
        const o = this.overview;
        return `Automation ${o.automationEnabled ? "ON" : "OFF"} · Test mode ${o.testMode ? "ON" : "OFF"} · Sent in last 24h: ${o.sentLast24h} of ${o.dailySendCap}`;
    }

    get tiles() {
        const o = this.overview;
        return [
            { key: "drafts", label: "Drafts to approve", value: o.draftsWaiting, cls: "tile" },
            {
                key: "review",
                label: "Needs review",
                value: o.needsReview,
                cls: o.needsReview > 0 ? "tile tile-warn" : "tile"
            },
            {
                key: "stuck",
                label: "Approved, never sent",
                value: o.stuckApproved,
                cls: o.stuckApproved > 0 ? "tile tile-bad" : "tile"
            },
            {
                key: "failed",
                label: "Failed (7 days)",
                value: o.failedLast7d,
                cls: o.failedLast7d > 0 ? "tile tile-bad" : "tile"
            },
            {
                key: "errors",
                label: "Errors (24h)",
                value: o.errorsLast24h,
                cls: o.errorsLast24h > 0 ? "tile tile-bad" : "tile"
            },
            {
                key: "warnings",
                label: "Warnings (24h)",
                value: o.warningsLast24h,
                cls: o.warningsLast24h > 0 ? "tile tile-warn" : "tile"
            },
            { key: "retries", label: "Retries pending", value: o.retriesPending, cls: "tile" }
        ];
    }

    get jobs() {
        return this.overview.jobs.map((j) => ({
            ...j,
            stateClass: j.scheduled ? "slds-badge slds-theme_success" : "slds-badge"
        }));
    }

    get drafts() {
        return this.overview.drafts.map((d) => ({
            ...d,
            title: [d.type, d.company || d.applicationName].filter((p) => p).join(" · "),
            confirming: this.confirmingId === d.id
        }));
    }

    get hasDrafts() {
        return this.overview.drafts.length > 0;
    }

    get attention() {
        return this.overview.attention.map((a) => ({
            ...a,
            badgeClass:
                a.status === "Needs Review" ? "slds-badge slds-theme_warning" : "slds-badge slds-theme_error"
        }));
    }

    get hasAttention() {
        return this.overview.attention.length > 0;
    }

    get issues() {
        return this.overview.issues.map((i) => ({
            ...i,
            badgeClass: i.level === "Error" ? "slds-badge slds-theme_error" : "slds-badge slds-theme_warning",
            retryText: i.nextRetryAt
                ? `Retry ${(i.retryCount || 0) + 1} queued`
                : i.retryCount
                  ? `Retried ${i.retryCount}x`
                  : ""
        }));
    }

    get hasIssues() {
        return this.overview.issues.length > 0;
    }

    messageOf(e) {
        return (e && e.body && e.body.message) || (e && e.message) || "";
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    handleRefresh() {
        this.loaded = false;
        this.load();
    }

    handleOpen(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({
            type: "standard__recordPage",
            attributes: { recordId: event.currentTarget.dataset.id, actionName: "view" }
        });
    }

    async handleCheckGmail() {
        this.gmailText = "Checking…";
        try {
            const s = await getGmailStatus();
            this.gmailOk = s.connected;
            this.gmailText = s.connected ? `Connected as ${s.email}` : s.message;
        } catch (e) {
            this.gmailOk = false;
            this.gmailText = this.messageOf(e) || "Could not check Gmail.";
        }
    }

    get gmailClass() {
        return this.gmailOk ? "gmail gmail-ok" : "gmail";
    }

    handleApprove(event) {
        this.confirmingId = event.currentTarget.dataset.id;
    }

    handleCancel() {
        this.confirmingId = null;
    }

    handleConfirmApprove(event) {
        const id = event.currentTarget.dataset.id;
        this.run(() => approveAndSendTest({ logId: id }));
    }

    handleMarkSent(event) {
        const id = event.currentTarget.dataset.id;
        this.run(() => markSent({ logId: id }));
    }

    handleMarkFailed(event) {
        const id = event.currentTarget.dataset.id;
        this.run(() => markFailed({ logId: id }));
    }

    handleRunRetries() {
        this.run(() => runRetriesNow(), true);
    }

    async run(action, isRetry) {
        if (this.busy) {
            return;
        }
        this.busy = true;
        try {
            const r = await action();
            this.confirmingId = null;
            if (isRetry) {
                this.toast(r.message, "", "info");
            } else if (r.ok) {
                this.toast(r.message, "", "success");
            } else {
                this.toast("Not done", r.message, "warning");
            }
            await this.load();
        } catch (e) {
            this.toast("Could not save", this.messageOf(e), "error");
        } finally {
            this.busy = false;
        }
    }
}

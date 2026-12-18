import { LightningElement } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getOverview from "@salesforce/apex/OutreachController.getOverview";
import importManagers from "@salesforce/apex/OutreachController.importManagers";
import runNow from "@salesforce/apex/OutreachController.runNow";
import scheduleNow from "@salesforce/apex/OutreachController.scheduleNow";

const MAX_BYTES = 1024 * 1024;

export default class JamsOutreach extends LightningElement {
    ov;
    errorText;
    busy = false;
    confirmingRun = false;
    importResult;

    connectedCallback() {
        this.load();
    }

    load = async () => {
        try {
            this.ov = await getOverview();
            this.errorText = undefined;
        } catch (e) {
            this.errorText = this.messageOf(e);
        }
    };

    get minScoreText() {
        return this.ov ? this.ov.minScore : 70;
    }

    get followUpText() {
        return this.ov ? this.ov.followUpDays : 3;
    }

    get automationText() {
        return this.ov.automationOn ? "ON" : "OFF";
    }
    get automationClass() {
        return this.ov.automationOn ? "chip on" : "chip off";
    }
    get enabledText() {
        return this.ov.enabled ? "ON" : "OFF";
    }
    get enabledClass() {
        return this.ov.enabled ? "chip on" : "chip off";
    }
    get modeText() {
        return this.ov.realRecipients
            ? "LIVE: emails go to hiring managers"
            : "TRIAL: emails go to your test address";
    }
    get modeClass() {
        return this.ov.realRecipients ? "chip live" : "chip trial";
    }
    get scheduleText() {
        return this.ov.scheduled ? "weekdays 10:30" : "OFF";
    }
    get scheduleClass() {
        return this.ov.scheduled ? "chip on" : "chip off";
    }
    get scheduledOff() {
        return this.ov && !this.ov.scheduled;
    }

    get setupHint() {
        const o = this.ov;
        if (!o.enabled) {
            return 'Outreach is off. Turn it on in Setup > Custom Settings > Outreach Setting > Manage: tick "Outreach Enabled". Leave "Send To Real Hiring Managers" off for a trial first.';
        }
        if (!o.realRecipients && !o.hasTestRecipient) {
            return "Trial mode needs a test recipient: set one in Setup > Custom Settings > JAMS Test Setting.";
        }
        if (!o.realRecipients) {
            return 'Trial mode: every outreach email goes to your test address. When you are happy, tick "Send To Real Hiring Managers" in the Outreach Setting.';
        }
        return null;
    }

    get rows() {
        return (this.ov.recent || []).map((r) => ({
            ...r,
            company: r.company || "Unknown",
            manager: r.manager || "",
            appUrl: `/lightning/r/Job_Application__c/${r.applicationId}/view`,
            statusText: r.replied ? "Replied" : r.status,
            statusClass: `status s-${(r.replied ? "replied" : r.status || "").toLowerCase().replace(/\s+/g, "-")}`,
            when: r.sentAt
                ? new Date(r.sentAt).toLocaleString(undefined, {
                      day: "numeric",
                      month: "short",
                      hour: "numeric",
                      minute: "2-digit"
                  })
                : ""
        }));
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get hasProblems() {
        return this.importResult && this.importResult.problems && this.importResult.problems.length > 0;
    }

    handleFile(event) {
        const file = event.target.files && event.target.files[0];
        if (!file) {
            return;
        }
        if (file.size > MAX_BYTES) {
            this.toast("File too large", "Keep the CSV under 1 MB.", "error");
            return;
        }
        const reader = new FileReader();
        reader.onload = async () => {
            this.busy = true;
            try {
                this.importResult = await importManagers({ csvText: reader.result });
                this.toast("Import finished", this.importResult.message, "success");
                await this.load();
            } catch (e) {
                this.toast("Import failed", this.messageOf(e), "error");
            } finally {
                this.busy = false;
            }
        };
        reader.readAsText(file);
    }

    // A live run emails real people and cannot be undone, so it asks first. The Ops Center
    // already does this for a test email to your own mailbox; the dangerous button had less
    // friction than the safe one.
    handleRun() {
        this.confirmingRun = true;
    }

    handleCancelRun() {
        this.confirmingRun = false;
    }

    async handleConfirmRun() {
        this.confirmingRun = false;
        this.busy = true;
        try {
            const message = await runNow();
            this.toast("Outreach", message, "info");
            await this.load();
        } catch (e) {
            this.toast("Outreach failed", this.messageOf(e), "error");
        } finally {
            this.busy = false;
        }
    }

    async handleSchedule() {
        this.busy = true;
        try {
            const message = await scheduleNow();
            this.toast("Schedule", message, "success");
            await this.load();
        } catch (e) {
            this.toast("Scheduling failed", this.messageOf(e), "error");
        } finally {
            this.busy = false;
        }
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    messageOf(e) {
        return (e && e.body && e.body.message) || (e && e.message) || "Something went wrong.";
    }
}

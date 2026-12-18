import { LightningElement } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getOpenings from "@salesforce/apex/OpeningExplorerController.getOpenings";
import setStatus from "@salesforce/apex/OpeningExplorerController.setStatus";
import createDrafts from "@salesforce/apex/ApplicationDraftController.createDrafts";

const ALL = "ALL";
const DEFAULT_FILTER = "Verification Pending";

const COLUMNS = [
    {
        label: "Opening",
        fieldName: "recordUrl",
        type: "url",
        sortable: true,
        initialWidth: 240,
        typeAttributes: { label: { fieldName: "name" }, target: "_blank" }
    },
    { label: "Company", fieldName: "company", type: "text", sortable: true },
    { label: "Location", fieldName: "location", type: "text", sortable: true },
    { label: "Experience", fieldName: "experience", type: "text", initialWidth: 120 },
    { label: "Source", fieldName: "source", type: "text", sortable: true, initialWidth: 120 },
    { label: "Status", fieldName: "status", type: "text", sortable: true, initialWidth: 160 },
    { label: "Match", fieldName: "matchScore", type: "number", sortable: true, initialWidth: 90 },
    { label: "Found", fieldName: "dateDiscovered", type: "date-local", sortable: true, initialWidth: 120 },
    {
        label: "Posting",
        fieldName: "jobUrl",
        type: "url",
        initialWidth: 100,
        typeAttributes: { label: "Open", target: "_blank" }
    }
];

// Which column field sorts by which row property.
const SORT_KEYS = { recordUrl: "name" };

// Status buttons only change the opening. Drafts have their own button.
const ACTIONS = [
    { label: "Mark verified (Open)", status: "Open", variant: "neutral" },
    { label: "Shortlist", status: "Shortlisted", variant: "brand" },
    { label: "Skip", status: "Skipped", variant: "neutral" },
    { label: "Close", status: "Closed", variant: "neutral" }
];

function experienceText(min, max) {
    const hasMin = min !== null && min !== undefined;
    const hasMax = max !== null && max !== undefined;
    if (!hasMin && !hasMax) {
        return "";
    }
    if (!hasMax) {
        return `${min}+ yrs`;
    }
    if (!hasMin) {
        return `up to ${max} yrs`;
    }
    return `${min}-${max} yrs`;
}

export default class JamsOpeningExplorer extends LightningElement {
    columns = COLUMNS;
    actions = ACTIONS;

    rawRows = [];
    statuses = [];
    statusFilter = DEFAULT_FILTER;
    search = "";
    truncated = false;
    limitUsed = 0;
    selectedIds = [];
    sortedBy;
    sortedDirection = "asc";
    busy = false;
    loadedOnce = false;
    error;

    searchTimer;
    requestCounter = 0;

    connectedCallback() {
        this.load();
    }

    disconnectedCallback() {
        clearTimeout(this.searchTimer);
    }

    async load() {
        const request = ++this.requestCounter;
        this.busy = true;
        try {
            const result = await getOpenings({
                status: this.statusFilter === ALL ? null : this.statusFilter,
                search: this.search
            });
            if (request !== this.requestCounter) {
                return; // a newer request is already running
            }
            this.rawRows = result.rows;
            this.statuses = result.statuses;
            this.truncated = result.truncated;
            this.limitUsed = result.limitUsed;
            this.selectedIds = this.selectedIds.filter((id) => result.rows.some((row) => row.id === id));
            this.error = undefined;
            this.loadedOnce = true;
        } catch (e) {
            if (request === this.requestCounter) {
                this.error = e;
            }
        } finally {
            if (request === this.requestCounter) {
                this.busy = false;
            }
        }
    }

    get rows() {
        const mapped = this.rawRows.map((row) => ({
            ...row,
            recordUrl: `/lightning/r/Job_Opening__c/${row.id}/view`,
            experience: experienceText(row.experienceMin, row.experienceMax)
        }));
        if (!this.sortedBy) {
            return mapped;
        }
        const key = SORT_KEYS[this.sortedBy] || this.sortedBy;
        const direction = this.sortedDirection === "asc" ? 1 : -1;
        return mapped.sort((a, b) => {
            const left = a[key];
            const right = b[key];
            if (left === right) {
                return 0;
            }
            // Empty values always sort last.
            if (left === null || left === undefined || left === "") {
                return 1;
            }
            if (right === null || right === undefined || right === "") {
                return -1;
            }
            if (typeof left === "number" && typeof right === "number") {
                return (left - right) * direction;
            }
            return String(left).localeCompare(String(right)) * direction;
        });
    }

    get statusOptions() {
        return [
            { label: "All statuses", value: ALL },
            ...this.statuses.map((status) => ({ label: status, value: status }))
        ];
    }

    get actionsDisabled() {
        return this.selectedIds.length === 0 || this.busy;
    }

    get countText() {
        const total = this.rawRows.length;
        const selected = this.selectedIds.length;
        const base = `${total} opening${total === 1 ? "" : "s"}`;
        return selected ? `${base}, ${selected} selected` : base;
    }

    get showEmpty() {
        return this.loadedOnce && !this.busy && this.rawRows.length === 0;
    }

    get errorMessage() {
        return this.messageOf(this.error) || "Unable to load openings.";
    }

    messageOf(e) {
        return (e && e.body && e.body.message) || (e && e.message) || "";
    }

    handleStatusChange(event) {
        this.statusFilter = event.detail.value;
        this.selectedIds = [];
        this.load();
    }

    handleSearch(event) {
        const value = event.target.value;
        clearTimeout(this.searchTimer);
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.searchTimer = setTimeout(() => {
            this.search = value;
            this.selectedIds = [];
            this.load();
        }, 400);
    }

    handleRefresh() {
        return this.load();
    }

    handleSelection(event) {
        this.selectedIds = event.detail.selectedRows.map((row) => row.id);
    }

    handleSort(event) {
        this.sortedBy = event.detail.fieldName;
        this.sortedDirection = event.detail.sortDirection;
    }

    async handleAction(event) {
        const newStatus = event.currentTarget.dataset.status;
        if (this.selectedIds.length === 0) {
            return;
        }
        this.busy = true;
        try {
            const outcome = await setStatus({ ids: this.selectedIds, newStatus });
            if (outcome.failed > 0) {
                this.toast(
                    "Some openings were not updated",
                    `${outcome.updated} updated, ${outcome.failed} failed. ${outcome.firstError || ""}`,
                    "warning"
                );
            } else {
                this.toast("Updated", `${outcome.updated} opening(s) set to ${newStatus}.`, "success");
            }
            this.selectedIds = [];
        } catch (e) {
            this.toast("Could not update the openings", this.messageOf(e), "error");
        }
        await this.load();
    }

    async handleCreateDrafts() {
        if (this.selectedIds.length === 0) {
            return;
        }
        this.busy = true;
        try {
            const r = await createDrafts({ openingIds: this.selectedIds });
            const parts = [];
            if (r.created) {
                parts.push(`${r.created} draft(s) created`);
            }
            if (r.alreadyHadApplication) {
                parts.push(`${r.alreadyHadApplication} already had an application`);
            }
            if (r.notShortlisted) {
                parts.push(`${r.notShortlisted} skipped (only Shortlisted openings qualify)`);
            }
            if (r.failed) {
                parts.push(`${r.failed} failed. ${r.firstError || ""}`);
            }
            let variant = "success";
            if (r.failed) {
                variant = "error";
            } else if (!r.created) {
                variant = "warning";
            }
            this.toast("Draft applications", parts.join("; ") || "Nothing to do.", variant);
            this.selectedIds = [];
        } catch (e) {
            this.toast("Could not create drafts", this.messageOf(e), "error");
        }
        await this.load();
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}

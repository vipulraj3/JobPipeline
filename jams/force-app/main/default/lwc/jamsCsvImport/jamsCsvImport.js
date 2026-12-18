import { LightningElement } from "lwc";
import preview from "@salesforce/apex/JobCsvImporter.preview";
import importCsv from "@salesforce/apex/JobCsvImporter.importCsv";

const COLUMNS = [
    { label: "Row", fieldName: "rowNumber", type: "number", initialWidth: 60 },
    { label: "Status", fieldName: "statusText", initialWidth: 150 },
    { label: "Company", fieldName: "company" },
    { label: "Title", fieldName: "title" },
    { label: "Location", fieldName: "location", initialWidth: 110 },
    { label: "Min", fieldName: "experienceMin", type: "number", initialWidth: 60 },
    { label: "Max", fieldName: "experienceMax", type: "number", initialWidth: 60 },
    { label: "Source", fieldName: "source", initialWidth: 110 },
    { label: "Problem", fieldName: "problemText", wrapText: true }
];

export default class JamsCsvImport extends LightningElement {
    columns = COLUMNS;
    csvText = "";
    previewedText;
    result;
    rows = [];
    counts;
    fileProblem;
    busy = false;

    get hasRows() {
        return this.rows.length > 0;
    }

    get hasResult() {
        return this.result !== undefined;
    }

    get cannotPreview() {
        return this.busy || !this.csvText.trim();
    }

    get cannotImport() {
        return this.busy || !this.counts || this.counts.ready === 0 || this.previewedText !== this.csvText;
    }

    get importLabel() {
        return this.counts ? "Import " + this.counts.ready + " opening(s)" : "Import";
    }

    get summaryText() {
        if (!this.counts) {
            return "";
        }
        return (
            this.counts.ready +
            " ready, " +
            this.counts.duplicates +
            " already exist or repeat, " +
            this.counts.invalid +
            " have problems."
        );
    }

    handleText(event) {
        this.csvText = event.target.value;
        this.fileProblem = undefined;
    }

    handleFile(event) {
        const file = event.target.files && event.target.files[0];
        if (!file) {
            return;
        }
        if (file.size > 100000) {
            this.fileProblem = "That file is too large. Use a file under 100 KB (about 200 rows).";
            return;
        }
        const reader = new FileReader();
        reader.onload = () => {
            this.csvText = String(reader.result || "");
            this.fileProblem = undefined;
            this.clearResults();
        };
        reader.onerror = () => {
            this.fileProblem = "Could not read that file.";
        };
        reader.readAsText(file);
    }

    clearResults() {
        this.rows = [];
        this.counts = undefined;
        this.previewedText = undefined;
        this.result = undefined;
    }

    async handlePreview() {
        this.clearResults();
        this.fileProblem = undefined;
        this.busy = true;
        try {
            const p = await preview({ csvText: this.csvText });
            if (p.problems && p.problems.length) {
                this.fileProblem = p.problems[0];
            } else {
                this.rows = p.rows.map((r) => ({
                    ...r,
                    rowNumber: r.rowNumber,
                    statusText: r.ready ? "Ready" : r.duplicate ? "Duplicate (skipped)" : "Problem (skipped)",
                    problemText: (r.problems || []).join(" ")
                }));
                this.counts = { ready: p.readyCount, duplicates: p.duplicateCount, invalid: p.invalidCount };
                this.previewedText = this.csvText;
            }
        } catch {
            this.fileProblem = "Could not read the CSV. Try again.";
        } finally {
            this.busy = false;
        }
    }

    async handleImport() {
        this.busy = true;
        try {
            this.result = await importCsv({ csvText: this.csvText });
            this.rows = [];
            this.counts = undefined;
            this.previewedText = undefined;
        } catch {
            this.fileProblem = "The import failed. Nothing was sent anywhere. Try Preview again.";
        } finally {
            this.busy = false;
        }
    }
}

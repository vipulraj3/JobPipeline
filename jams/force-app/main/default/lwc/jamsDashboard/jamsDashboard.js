import { LightningElement, wire } from "lwc";
import { refreshApex } from "@salesforce/apex";
import getSummary from "@salesforce/apex/DashboardController.getSummary";
import getInsights from "@salesforce/apex/DashboardInsightsController.getInsights";

// Categorical colors follow the source, never its rank (validated default palette, light mode).
const SOURCE_COLORS = {
    Jooble: "#257de0",
    JSearch: "#f47230",
    Adzuna: "#00b894",
    Remotive: "#f2a600",
    Naukri: "#ee7fac",
    LinkedIn: "#008a17",
    "Company site": "#6a4ce2",
    "Alert email": "#ec4647"
};
const OTHER_COLOR = "#a0a0a0";
const MAX_SLICES = 6;
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

export default class JamsDashboard extends LightningElement {
    summary;
    insights;
    error;
    wiredSummaryResult;
    wiredInsightsResult;

    @wire(getSummary)
    wiredSummary(result) {
        this.wiredSummaryResult = result;
        if (result.data) {
            this.summary = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.error = result.error;
            this.summary = undefined;
        }
    }

    @wire(getInsights)
    wiredInsights(result) {
        this.wiredInsightsResult = result;
        if (result.data) {
            this.insights = result.data;
        } else if (result.error) {
            // The dashboard still works without the extra panels.
            this.insights = undefined;
        }
    }

    // ---------- Hero ----------
    get greeting() {
        const hour = new Date().getHours();
        if (hour < 12) {
            return "Good morning";
        }
        return hour < 17 ? "Good afternoon" : "Good evening";
    }

    get todayText() {
        return new Date().toLocaleDateString(undefined, {
            weekday: "long",
            day: "numeric",
            month: "long"
        });
    }

    get heroLine() {
        const i = this.insights;
        const s = this.summary;
        if (!s) {
            return "Loading your job search...";
        }
        const parts = [];
        if (i && i.newOpenings7Days) {
            parts.push(`${i.newOpenings7Days} new openings this week`);
        }
        if (s.followUpsDue) {
            parts.push(`${s.followUpsDue} follow-up${s.followUpsDue === 1 ? "" : "s"} due`);
        }
        if (s.repliesLast7Days) {
            parts.push(`${s.repliesLast7Days} repl${s.repliesLast7Days === 1 ? "y" : "ies"} this week`);
        }
        return parts.length ? parts.join(" · ") : "Your job search at a glance";
    }

    get automationText() {
        return this.summary.automationEnabled ? "ON" : "OFF";
    }

    get testText() {
        return this.summary.testMode ? "ON" : "OFF";
    }

    get automationChipClass() {
        return this.summary.automationEnabled ? "chip chip-on" : "chip chip-off";
    }

    get testChipClass() {
        return this.summary.testMode ? "chip chip-safe" : "chip chip-warn";
    }

    get liveWarning() {
        return this.summary.automationEnabled && !this.summary.testMode;
    }

    // ---------- KPI tiles ----------
    get primaryTiles() {
        const s = this.summary;
        const i = this.insights || {};
        return [
            this.tile(
                "verify",
                "To verify",
                s.pendingVerification,
                "Openings awaiting your check",
                "utility:search",
                "blue"
            ),
            this.tile(
                "strong",
                "Strong matches",
                i.strongMatches || 0,
                "Score 70+ waiting for you",
                "utility:favorite",
                "violet"
            ),
            this.tile(
                "active",
                "Active applications",
                s.activeApplications,
                "Applied or follow-up due",
                "utility:send",
                "aqua"
            ),
            this.tile(
                "due",
                "Follow-ups due",
                s.followUpsDue,
                s.followUpsDue > 0 ? "Due today or overdue" : "All caught up",
                "utility:clock",
                "orange",
                s.followUpsDue > 0
            )
        ];
    }

    tile(key, label, value, hint, icon, tone, alert = false) {
        return {
            key,
            label,
            value,
            hint,
            icon,
            alert,
            cardClass: alert ? "kpi kpi-alert" : "kpi",
            iconClass: `kpi-icon tone-${tone}`
        };
    }

    get secondaryTiles() {
        const s = this.summary;
        const i = this.insights || {};
        return [
            { key: "drafts", label: "Drafts to review", value: s.draftsToReview, icon: "utility:edit" },
            {
                key: "week",
                label: "Follow-ups this week",
                value: s.followUpsThisWeek,
                icon: "utility:date_input"
            },
            { key: "replies", label: "Replies (7 days)", value: s.repliesLast7Days, icon: "utility:email" },
            {
                key: "new",
                label: "New openings (7 days)",
                value: i.newOpenings7Days || 0,
                icon: "utility:new"
            },
            { key: "short", label: "Shortlisted", value: s.shortlisted, icon: "utility:check" }
        ];
    }

    // ---------- Top matches ----------
    get matches() {
        const list = (this.insights && this.insights.topMatches) || [];
        return list.map((m) => ({
            ...m,
            company: m.company || "Unknown company",
            location: m.location || "No location",
            source: m.source || "Manual",
            recordUrl: `/lightning/r/Job_Opening__c/${m.id}/view`,
            scoreTitle: `Match Score ${m.score} of 100`,
            ringStyle: `background: conic-gradient(#257de0 ${m.score * 3.6}deg, #e3e8ef 0deg);`
        }));
    }

    get hasMatches() {
        return this.matches.length > 0;
    }

    // ---------- Pipeline ----------
    get statusRows() {
        const rows = this.summary.statusCounts.filter((row) => row.total > 0);
        const max = Math.max(1, ...rows.map((row) => row.total));
        return rows.map((row) => ({
            status: row.status,
            total: row.total,
            tooltip: `${row.status}: ${row.total}`,
            barStyle: `width: ${Math.max(4, Math.round((row.total / max) * 100))}%`
        }));
    }

    get hasPipeline() {
        return this.statusRows.length > 0;
    }

    get applicationTotal() {
        return this.summary.statusCounts.reduce((sum, row) => sum + row.total, 0);
    }

    // ---------- Sources donut ----------
    get sourceTotal() {
        const list = (this.insights && this.insights.sources) || [];
        return list.reduce((sum, s) => sum + s.total, 0);
    }

    get sourceSegments() {
        const list = ((this.insights && this.insights.sources) || [])
            .slice()
            .sort((a, b) => b.total - a.total);
        const total = this.sourceTotal;
        if (!total) {
            return [];
        }
        let shown = list;
        if (list.length > MAX_SLICES) {
            const rest = list.slice(MAX_SLICES - 1).reduce((sum, s) => sum + s.total, 0);
            shown = [...list.slice(0, MAX_SLICES - 1), { source: "Other sources", total: rest }];
        }
        const gap = shown.length > 1 ? 0.8 : 0;
        let cumulative = 0;
        return shown.map((s) => {
            const pct = (s.total / total) * 100;
            const length = Math.max(0.1, pct - gap);
            const seg = {
                source: s.source,
                total: s.total,
                color: SOURCE_COLORS[s.source] || OTHER_COLOR,
                dash: `${length} ${100 - length}`,
                offset: `${25 - cumulative}`,
                pctText: `${Math.round(pct)}%`,
                tooltip: `${s.source}: ${s.total} (${Math.round(pct)}%)`
            };
            seg.swatchStyle = `background: ${seg.color};`;
            cumulative += pct;
            return seg;
        });
    }

    get hasSources() {
        return this.sourceTotal > 0;
    }

    get donutLabel() {
        return this.sourceSegments.map((s) => s.tooltip).join(", ");
    }

    // ---------- Interviews ----------
    get interviews() {
        const list = (this.insights && this.insights.interviews) || [];
        return list.map((i) => {
            const when = new Date(i.scheduledAt);
            return {
                id: i.id,
                round: i.round || "Interview",
                company: i.company || "Company not set",
                month: MONTHS[when.getMonth()],
                day: when.getDate(),
                time: when.toLocaleTimeString(undefined, { hour: "numeric", minute: "2-digit" }),
                recordUrl: `/lightning/r/Interview__c/${i.id}/view`
            };
        });
    }

    get hasInterviews() {
        return this.interviews.length > 0;
    }

    // ---------- Misc ----------
    get errorMessage() {
        return (this.error && this.error.body && this.error.body.message) || "Unable to load the dashboard.";
    }

    handleRefresh() {
        return Promise.all([refreshApex(this.wiredSummaryResult), refreshApex(this.wiredInsightsResult)]);
    }
}

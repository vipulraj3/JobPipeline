import { LightningElement } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getBoard from "@salesforce/apex/ReferralBoardController.getBoard";
import moveCard from "@salesforce/apex/ReferralBoardController.moveCard";

const COLUMN_ACCENTS = {
    Asked: "#0176d3",
    Agreed: "#2e844a",
    Submitted: "#032d60",
    "No response": "#706e6b",
    Declined: "#ba0517"
};

export default class JamsReferralBoard extends NavigationMixin(LightningElement) {
    cards = [];
    statuses = [];
    truncated = false;
    limitUsed = 0;
    loaded = false;
    error;
    busy = false;
    hoverStatus = null;
    draggedId = null;

    connectedCallback() {
        this.load();
    }

    async load() {
        try {
            const board = await getBoard();
            this.cards = board.cards;
            this.statuses = board.statuses;
            this.truncated = board.truncated;
            this.limitUsed = board.limitUsed;
            this.error = undefined;
            this.loaded = true;
        } catch (e) {
            this.error = e;
            this.loaded = false;
        }
    }

    get hasNoCards() {
        return this.cards.length === 0;
    }

    get statusOptions() {
        return this.statuses.map((status) => ({ value: status, label: status }));
    }

    get columns() {
        const names = [...this.statuses];
        // Referrals with no status would be invisible, so give them a column.
        if (this.cards.some((card) => !card.status)) {
            names.unshift("");
        }
        return names.map((status) => {
            const cards = this.cards
                .filter((card) => (card.status || "") === status)
                .map((card) => this.decorate(card));
            const hovering = this.hoverStatus !== null && this.hoverStatus === status;
            return {
                key: status || "none",
                status,
                label: status || "No status",
                cards,
                count: cards.length,
                className: hovering ? "column column-hover" : "column",
                headerStyle: `border-top: 3px solid ${COLUMN_ACCENTS[status] || "#706e6b"}`
            };
        });
    }

    decorate(card) {
        const detail = [card.company, card.jobTitle].filter((part) => part).join(" · ");
        return {
            ...card,
            detail: detail || "No company linked",
            askedText: card.dateAsked ? `Asked ${card.dateAsked}` : "",
            relationshipLabel: card.relationship || "",
            className: "card" + (card.id === this.draggedId ? " card-dragging" : "")
        };
    }

    get errorMessage() {
        return this.messageOf(this.error) || "Unable to load the referral board.";
    }

    messageOf(e) {
        return (e && e.body && e.body.message) || (e && e.message) || "";
    }

    handleRefresh() {
        return this.load();
    }

    handleNew() {
        this[NavigationMixin.Navigate]({
            type: "standard__objectPage",
            attributes: { objectApiName: "Referral__c", actionName: "new" }
        });
    }

    handleDragStart(event) {
        const id = event.currentTarget.dataset.id;
        event.dataTransfer.setData("text/plain", id);
        event.dataTransfer.effectAllowed = "move";
        // Restyle after the browser has captured the drag image.
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => {
            this.draggedId = id;
        }, 0);
    }

    handleDragEnd() {
        this.draggedId = null;
        this.hoverStatus = null;
    }

    handleDragOver(event) {
        event.preventDefault();
        event.dataTransfer.dropEffect = "move";
        this.hoverStatus = event.currentTarget.dataset.status;
    }

    handleDrop(event) {
        event.preventDefault();
        const id = event.dataTransfer.getData("text/plain");
        const status = event.currentTarget.dataset.status;
        this.draggedId = null;
        this.hoverStatus = null;
        this.move(id, status);
    }

    handleMenuSelect(event) {
        this.move(event.currentTarget.dataset.id, event.detail.value);
    }

    handleOpen(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({
            type: "standard__recordPage",
            attributes: {
                recordId: event.currentTarget.dataset.id,
                objectApiName: "Referral__c",
                actionName: "view"
            }
        });
    }

    async move(id, status) {
        const card = this.cards.find((c) => c.id === id);
        // An empty status is the "No status" column: it is not a valid target.
        if (!card || !status || card.status === status || this.busy) {
            return;
        }
        const before = this.cards;
        this.cards = before.map((c) => (c.id === id ? { ...c, status } : c));
        this.busy = true;
        try {
            const saved = await moveCard({ referralId: id, newStatus: status });
            this.cards = this.cards.map((c) => (c.id === id ? saved : c));
            this.toast("Moved", `${saved.name} is now ${saved.status}.`, "success");
        } catch (e) {
            this.cards = before;
            this.toast("Could not move the referral", this.messageOf(e), "error");
        } finally {
            this.busy = false;
        }
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}

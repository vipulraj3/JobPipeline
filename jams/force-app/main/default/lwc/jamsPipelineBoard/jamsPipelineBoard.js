import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getBoard from '@salesforce/apex/PipelineController.getBoard';
import moveCard from '@salesforce/apex/PipelineController.moveCard';

function todayIso() {
    const d = new Date();
    const month = String(d.getMonth() + 1).padStart(2, '0');
    const day = String(d.getDate()).padStart(2, '0');
    return `${d.getFullYear()}-${month}-${day}`;
}

export default class JamsPipelineBoard extends NavigationMixin(LightningElement) {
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

    get statusOptions() {
        return this.statuses.map((status) => ({ value: status, label: status }));
    }

    get columns() {
        const today = todayIso();
        const names = [...this.statuses];
        // Applications with no status would be invisible, so give them a column.
        if (this.cards.some((card) => !card.status)) {
            names.unshift('');
        }
        return names.map((status) => {
            const cards = this.cards
                .filter((card) => (card.status || '') === status)
                .map((card) => this.decorate(card, today));
            const hovering = this.hoverStatus !== null && this.hoverStatus === status;
            return {
                key: status || 'none',
                status,
                label: status || 'No status',
                cards,
                count: cards.length,
                className: hovering ? 'column column-hover' : 'column'
            };
        });
    }

    decorate(card, today) {
        const due = card.nextFollowUpDate && card.nextFollowUpDate <= today;
        let followUpText = '';
        if (card.nextFollowUpDate) {
            followUpText = (due ? 'Follow-up due ' : 'Follow-up ') + card.nextFollowUpDate;
        }
        return {
            ...card,
            title: card.jobTitle || '(no opening linked)',
            company: card.company || '',
            followUpText,
            followUpClass: due
                ? 'slds-text-body_small slds-text-color_error'
                : 'slds-text-body_small slds-text-color_weak',
            className:
                'card slds-box slds-box_x-small slds-m-bottom_x-small' +
                (card.id === this.draggedId ? ' card-dragging' : '')
        };
    }

    get errorMessage() {
        return this.messageOf(this.error) || 'Unable to load the pipeline board.';
    }

    messageOf(e) {
        return (e && e.body && e.body.message) || (e && e.message) || '';
    }

    handleRefresh() {
        return this.load();
    }

    handleDragStart(event) {
        const id = event.currentTarget.dataset.id;
        event.dataTransfer.setData('text/plain', id);
        event.dataTransfer.effectAllowed = 'move';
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
        event.dataTransfer.dropEffect = 'move';
        this.hoverStatus = event.currentTarget.dataset.status;
    }

    handleDrop(event) {
        event.preventDefault();
        const id = event.dataTransfer.getData('text/plain');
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
            type: 'standard__recordPage',
            attributes: {
                recordId: event.currentTarget.dataset.id,
                objectApiName: 'Job_Application__c',
                actionName: 'view'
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
            const saved = await moveCard({ applicationId: id, newStatus: status });
            this.cards = this.cards.map((c) => (c.id === id ? saved : c));
            this.toast('Moved', `${saved.name} is now ${saved.status}.`, 'success');
        } catch (e) {
            this.cards = before;
            this.toast('Could not move the application', this.messageOf(e), 'error');
        } finally {
            this.busy = false;
        }
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}

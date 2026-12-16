import { LightningElement } from 'lwc';
import getStatus from '@salesforce/apex/GmailConnection.getStatus';

export default class JamsGmailStatus extends LightningElement {
    status;
    loading = true;
    failed = false;

    connectedCallback() {
        this.check();
    }

    async check() {
        this.loading = true;
        this.failed = false;
        try {
            this.status = await getStatus();
        } catch (e) {
            this.status = undefined;
            this.failed = true;
        } finally {
            this.loading = false;
        }
    }

    handleRecheck() {
        this.check();
    }

    get isConnected() {
        return !this.loading && !this.failed && this.status?.connected === true;
    }

    get isNotConnected() {
        return !this.loading && !this.isConnected;
    }

    get connectedText() {
        const email = this.status?.email;
        return email ? 'Gmail connected as ' + email : 'Gmail connected';
    }

    get problemText() {
        return this.failed ? 'Could not check the Gmail connection.' : this.status?.message;
    }
}

import { LightningElement, api } from 'lwc';
import preview from '@salesforce/apex/EmailComposer.preview';
import saveDraft from '@salesforce/apex/EmailDraftService.saveDraft';

export default class JamsEmailComposer extends LightningElement {
    @api recordId;

    templateType = 'Initial Application';
    preview;
    problemText;
    savedText;
    busy = false;

    typeOptions = [
        { label: 'Initial application', value: 'Initial Application' },
        { label: 'First follow-up', value: 'Follow-up 1' },
        { label: 'Final follow-up', value: 'Follow-up 2' }
    ];

    get hasPreview() {
        return this.preview?.ready === true;
    }

    get cannotSave() {
        return this.busy || !this.hasPreview;
    }

    handleTypeChange(event) {
        this.templateType = event.detail.value;
        this.clear();
    }

    clear() {
        this.preview = undefined;
        this.problemText = undefined;
        this.savedText = undefined;
    }

    async handlePreview() {
        this.clear();
        this.busy = true;
        try {
            const result = await preview({ applicationId: this.recordId, templateType: this.templateType });
            if (result.ready) {
                this.preview = result;
            } else {
                this.problemText = result.problem;
            }
        } catch (e) {
            this.problemText = 'Could not prepare the email. Try again.';
        } finally {
            this.busy = false;
        }
    }

    async handleSave() {
        this.savedText = undefined;
        this.problemText = undefined;
        this.busy = true;
        try {
            const result = await saveDraft({ applicationId: this.recordId, templateType: this.templateType });
            if (result.saved) {
                this.savedText = result.message;
            } else {
                this.problemText = result.message;
            }
        } catch (e) {
            this.problemText = 'Could not save the draft. Try again.';
        } finally {
            this.busy = false;
        }
    }
}

import { createElement } from 'lwc';
import JamsOpsCenter from 'c/jamsOpsCenter';
import getOverview from '@salesforce/apex/OpsCenterController.getOverview';
import approveAndSendTest from '@salesforce/apex/OpsCenterController.approveAndSendTest';

jest.mock('@salesforce/apex/OpsCenterController.getOverview', () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock(
    '@salesforce/apex/OpsCenterController.approveAndSendTest',
    () => ({ default: jest.fn() }),
    { virtual: true }
);
jest.mock('@salesforce/apex/OpsCenterController.markSent', () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock('@salesforce/apex/OpsCenterController.markFailed', () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock('@salesforce/apex/OpsCenterController.runRetriesNow', () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock('@salesforce/apex/GmailConnection.getStatus', () => ({ default: jest.fn() }), {
    virtual: true
});

const OVERVIEW = {
    automationEnabled: false,
    testMode: true,
    dailySendCap: 20,
    sentLast24h: 0,
    draftsWaiting: 1,
    needsReview: 0,
    stuckApproved: 2,
    failedLast7d: 0,
    errorsLast24h: 0,
    warningsLast24h: 0,
    retriesPending: 0,
    jobs: [],
    drafts: [
        {
            id: 'a00000000000001',
            applicationId: 'a01000000000001',
            applicationName: 'APP-1',
            company: 'Infosys',
            type: 'Initial Application',
            recipient: 'someone@example.com',
            subject: 'Hello',
            bodyPreview: 'Body',
            createdAt: '2026-12-18T10:00:00.000Z'
        }
    ],
    attention: [],
    issues: []
};

function flush() {
    return Promise.resolve().then(() => Promise.resolve());
}

describe('jamsOpsCenter', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    async function render() {
        getOverview.mockResolvedValue(OVERVIEW);
        const el = createElement('c-jams-ops-center', { is: JamsOpsCenter });
        document.body.appendChild(el);
        await flush();
        return el;
    }

    function labelled(el, text) {
        return [...el.shadowRoot.querySelectorAll('lightning-button')].find(
            (b) => b.label === text
        );
    }

    it('surfaces emails approved but never sent', async () => {
        const el = await render();
        const tiles = [...el.shadowRoot.querySelectorAll('.tiles .tile-label')].map(
            (n) => n.textContent
        );
        expect(tiles).toContain('Approved, never sent');
    });

    it('shows the stuck count and marks it as bad', async () => {
        const el = await render();
        const labels = [...el.shadowRoot.querySelectorAll('.tiles > div')];
        const stuck = labels.find(
            (d) => d.querySelector('.tile-label').textContent === 'Approved, never sent'
        );
        expect(stuck.querySelector('.tile-value').textContent).toBe('2');
        expect(stuck.className).toContain('tile-bad');
    });

    it('approving asks for confirmation before it sends', async () => {
        const el = await render();

        labelled(el, 'Approve and send test').click();
        await flush();

        expect(approveAndSendTest).not.toHaveBeenCalled();
        expect(labelled(el, 'Yes, send test email')).toBeDefined();
    });

    it('sends only after the confirmation is clicked', async () => {
        const el = await render();
        approveAndSendTest.mockResolvedValue({ ok: true, message: 'Approved.' });

        labelled(el, 'Approve and send test').click();
        await flush();
        labelled(el, 'Yes, send test email').click();
        await flush();

        expect(approveAndSendTest).toHaveBeenCalledTimes(1);
        expect(approveAndSendTest).toHaveBeenCalledWith({ logId: 'a00000000000001' });
    });
});

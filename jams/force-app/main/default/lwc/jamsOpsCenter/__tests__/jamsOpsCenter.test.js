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

    it('surfaces emails approved but never sent', async () => {
        getOverview.mockResolvedValue(OVERVIEW);
        const el = createElement('c-jams-ops-center', { is: JamsOpsCenter });
        document.body.appendChild(el);
        await flush();

        const stuck = el.tiles.find((t) => t.key === 'stuck');
        expect(stuck).toBeDefined();
        expect(stuck.value).toBe(2);
        expect(stuck.cls).toContain('tile-bad');
    });

    it('approving asks for confirmation before it sends', async () => {
        getOverview.mockResolvedValue(OVERVIEW);
        const el = createElement('c-jams-ops-center', { is: JamsOpsCenter });
        document.body.appendChild(el);
        await flush();

        el.handleApprove({ currentTarget: { dataset: { id: 'a00000000000001' } } });
        await flush();

        expect(approveAndSendTest).not.toHaveBeenCalled();
        expect(el.drafts[0].confirming).toBe(true);
    });
});

import { createElement } from 'lwc';
import JamsOutreach from 'c/jamsOutreach';
import getOverview from '@salesforce/apex/OutreachController.getOverview';
import runNow from '@salesforce/apex/OutreachController.runNow';

jest.mock(
    '@salesforce/apex/OutreachController.getOverview',
    () => ({ default: jest.fn() }),
    { virtual: true }
);
jest.mock(
    '@salesforce/apex/OutreachController.runNow',
    () => ({ default: jest.fn() }),
    { virtual: true }
);
jest.mock('@salesforce/apex/OutreachController.importManagers', () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock('@salesforce/apex/OutreachController.scheduleNow', () => ({ default: jest.fn() }), {
    virtual: true
});

const LIVE = {
    automationOn: true,
    enabled: true,
    realRecipients: true,
    scheduled: false,
    hasTestRecipient: true,
    dailyLimit: 10,
    minScore: 70,
    followUpDays: 3,
    sentToday: 0,
    managers: 4,
    awaitingReply: 0,
    replied: 0,
    recent: []
};

function build() {
    const el = createElement('c-jams-outreach', { is: JamsOutreach });
    document.body.appendChild(el);
    return el;
}

function flush() {
    return Promise.resolve().then(() => Promise.resolve());
}

describe('jamsOutreach run guard', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it('does not send on the first click of Run now', async () => {
        getOverview.mockResolvedValue(LIVE);
        const el = build();
        await flush();

        el.shadowRoot.querySelector('button.btn').click();
        await flush();

        expect(runNow).not.toHaveBeenCalled();
    });

    it('warns that real hiring managers will be emailed in live mode', async () => {
        getOverview.mockResolvedValue(LIVE);
        const el = build();
        await flush();

        el.shadowRoot.querySelector('button.btn').click();
        await flush();

        expect(el.shadowRoot.querySelector('.confirm-run').textContent).toContain(
            'real hiring managers'
        );
    });

    it('sends only after the run is confirmed', async () => {
        getOverview.mockResolvedValue(LIVE);
        runNow.mockResolvedValue('1 new email(s) queued.');
        const el = build();
        await flush();

        el.shadowRoot.querySelector('button.btn').click();
        await flush();
        el.shadowRoot.querySelector('button.btn-danger').click();
        await flush();

        expect(runNow).toHaveBeenCalledTimes(1);
    });

    it('cancelling leaves nothing sent', async () => {
        getOverview.mockResolvedValue(LIVE);
        const el = build();
        await flush();

        el.shadowRoot.querySelector('button.btn').click();
        await flush();
        const buttons = [...el.shadowRoot.querySelectorAll('.confirm-run button')];
        buttons.find((b) => b.textContent.includes('Cancel')).click();
        await flush();

        expect(runNow).not.toHaveBeenCalled();
        expect(el.shadowRoot.querySelector('.confirm-run')).toBeNull();
    });

    it('says trial mode when real sending is off', async () => {
        getOverview.mockResolvedValue({ ...LIVE, realRecipients: false });
        const el = build();
        await flush();

        el.shadowRoot.querySelector('button.btn').click();
        await flush();

        expect(el.shadowRoot.querySelector('.confirm-run').textContent).toContain('test address');
    });
});

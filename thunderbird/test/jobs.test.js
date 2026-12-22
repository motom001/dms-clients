import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { Jobs, allMessages } from '../extension/lib/jobs.js';
import { fakeBrowser } from './fake-browser.js';

const connection = { address: 'https://dms.example.org', pattern: 'https://dms.example.org/*', key: 'dms_test' };
const mails = (n) => Array.from({ length: n }, (_, i) => ({ id: i + 1, subject: `Rechnung ${i + 1}`, headerMessageId: `m${i + 1}@example.org` }));

/** Answers like Ablago; `refuse(n)` gives a status for the n-th delivery. */
function ablago(refuse = () => 0) {
  let n = 0;
  const calls = [];
  const fetch = async (url, { method }) => {
    calls.push(`${method} ${new URL(url).pathname}`);
    if (method === 'GET') return Response.json({ neu: true, link: `/ablage/post/${url.split('/').pop()}` });
    const status = refuse(++n);
    return status ? Response.json({}, { status }) : Response.json({ id: `p${n}` }, { status: 201 });
  };
  return { fetch, posts: () => calls.filter((c) => c.startsWith('POST')).length };
}

describe('sending jobs', () => {
  it('sends every email once, in order, with a link', async () => {
    const server = ablago();
    const jobs = new Jobs(fakeBrowser({ connection }), server);
    const { id } = await jobs.create(mails(3));
    await Promise.all([jobs.run(id), jobs.run(id)]);
    const job = await jobs.get(id);
    assert.equal(job.state, 'done');
    assert.deepEqual(job.items.map((i) => [i.state, i.link]), [1, 2, 3].map((n) => ['sent', `https://dms.example.org/ablage/post/p${n}`]));
    assert.equal(server.posts(), 3);
  });

  it('does not send the same email twice unless asked', async () => {
    const server = ablago();
    const jobs = new Jobs(fakeBrowser({ connection }), server);
    await jobs.run((await jobs.create(mails(1))).id);
    const second = await jobs.create(mails(1));
    assert.deepEqual([second.state, second.items[0].before, second.items[0].link], ['done', true, 'https://dms.example.org/ablage/post/p1']);
    const mixed = await jobs.create(mails(2));
    assert.deepEqual([mixed.state, mixed.items.map((i) => i.state)], ['ready', ['sent', 'waiting']]);
    const again = await jobs.create(mails(1), true);
    await jobs.run(again.id);
    assert.equal(server.posts(), 2);
  });

  it('goes on after a problem with one email', async () => {
    const jobs = new Jobs(fakeBrowser({ connection }), ablago((n) => (n === 2 ? 422 : 0)));
    const { id } = await jobs.create(mails(3));
    await jobs.run(id);
    assert.deepEqual((await jobs.get(id)).items.map((i) => i.error ?? i.state), ['sent', 'unreadable', 'sent']);
  });

  it('stops at the limit and sends only the rest on retry', async () => {
    let full = true;
    const server = ablago((n) => (full && n > 2 ? 429 : 0));
    const jobs = new Jobs(fakeBrowser({ connection }), server);
    const { id } = await jobs.create(mails(5));
    await jobs.run(id);
    assert.deepEqual((await jobs.get(id)).items.map((i) => i.error ?? i.state), ['sent', 'sent', 'limit', 'limit', 'limit']);
    assert.equal(server.posts(), 3);
    full = false;
    await jobs.run(id, true);
    assert.ok((await jobs.get(id)).items.every((i) => i.state === 'sent' && !i.error));
    assert.equal(server.posts(), 6);
  });

  it('sends nothing without connection or permission', async () => {
    for (const [options, error] of [[{}, 'not_connected'], [{ connection, allowed: false }, 'permission']]) {
      const server = ablago();
      const jobs = new Jobs(fakeBrowser(options), server);
      const { id } = await jobs.create(mails(1));
      await jobs.run(id);
      assert.equal((await jobs.get(id)).items[0].error, error);
      assert.equal(server.posts(), 0);
    }
  });

  it('says when Thunderbird cannot load an email', async () => {
    const raw = async () => Promise.reject(new Error('offline'));
    const jobs = new Jobs(fakeBrowser({ connection, raw }), ablago());
    const { id } = await jobs.create(mails(1));
    await jobs.run(id);
    assert.equal((await jobs.get(id)).items[0].error, 'message');
  });

  it('counts as sent when only the question for the link fails', async () => {
    const { fetch } = ablago();
    const jobs = new Jobs(fakeBrowser({ connection }), {
      fetch: (url, o) => (o.method === 'GET' ? Promise.reject(new TypeError('gone')) : fetch(url, o)),
    });
    const { id } = await jobs.create(mails(1));
    await jobs.run(id);
    assert.deepEqual((await jobs.get(id)).items[0].state, 'sent');
  });

  it('marks what was on its way as unclear after an interruption', async () => {
    const browser = fakeBrowser({ connection });
    const jobs = new Jobs(browser, ablago());
    const job = await jobs.create(mails(2));
    job.state = 'running';
    job.items[0].state = 'sending';
    await browser.storage.session.set({ [`job:${job.id}`]: job });
    await jobs.recover();
    const after = await jobs.get(job.id);
    assert.equal(after.state, 'done');
    assert.equal(after.items[0].error, 'unclear');
  });

  it('keeps neither key nor content in a job, and only the last jobs', async () => {
    const browser = fakeBrowser({ connection });
    const jobs = new Jobs(browser, ablago());
    for (let i = 0; i < 25; i++) await jobs.run((await jobs.create(mails(1), true)).id);
    assert.equal((await jobs.all()).length, 20);
    assert.ok(!JSON.stringify(browser.storage.session.data).includes('dms_test'));
  });
});

it('reads a selection to its last page', async () => {
  const pages = { b: { id: 'c', messages: [2] }, c: { id: null, messages: [3] } };
  const browser = { messages: { continueList: async (id) => pages[id] } };
  assert.deepEqual(await allMessages(browser, { id: 'b', messages: [1] }), [1, 2, 3]);
  assert.deepEqual(await allMessages(browser, undefined), []);
});

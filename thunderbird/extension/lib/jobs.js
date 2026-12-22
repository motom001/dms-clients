/**
 * Sending jobs. The background page works on them; the send page only shows them. That way an email arrives even if
 * the person closes the little window right after the click.
 *
 * Everything here lives in `storage.session`: in memory, gone when Thunderbird quits. The content of an email is never
 * stored, only its subject for the display.
 */
import { Ablago, AblagoError, fileName } from './ablago.js';

/** These concern every email of a job, not just one: stop instead of failing a hundred times. */
const STOPS_JOB = new Set(['disconnected', 'forbidden', 'limit', 'unreachable', 'unavailable', 'redirect', 'no_ablago', 'not_connected', 'permission']);
/** Thunderbird ends an idle background page after 30 seconds, even while a request is still running. */
const KEEP_ALIVE_MS = 10_000;
const JOBS_KEPT = 20;
const SENT_KEPT = 500;

/**
 * @typedef {{ id: number, subject: string, mid: string, state: 'waiting'|'sending'|'sent'|'failed', isNew?: boolean,
 *   link?: string|null, before?: boolean, error?: string }} Item
 * @typedef {{ id: string, state: 'ready'|'running'|'done', created: number, items: Item[] }} Job
 */

export const jobKey = (id) => `job:${id}`;

export class Jobs {
  #running = new Set();
  #sentQueue = Promise.resolve();

  constructor(browser, { fetch } = {}) {
    this.browser = browser;
    this.fetch = fetch;
  }

  /** @returns {Promise<Job|undefined>} */
  async get(id) {
    return (await this.browser.storage.session.get(jobKey(id)))[jobKey(id)];
  }

  async all() {
    const all = await this.browser.storage.session.get(null);
    return Object.entries(all).flatMap(([k, v]) => (k.startsWith('job:') ? [v] : []));
  }

  #save(job) {
    return this.browser.storage.session.set({ [jobKey(job.id)]: job });
  }

  /** After the background page was ended in the middle: what was on its way is unclear, the rest can still be sent. */
  async recover() {
    for (const job of await this.all()) {
      if (job.state !== 'running' || this.#running.has(job.id)) continue;
      for (const i of job.items) if (i.state === 'sending') Object.assign(i, { state: 'failed', error: 'unclear' });
      job.state = 'done';
      await this.#save(job);
    }
  }

  /** New job for these messages. Emails already sent since Thunderbird started count as done, unless `again`. */
  async create(messages, again = false) {
    const jobs = await this.all();
    const ids = messages.map((m) => m.id).join();
    const active = jobs.find((j) => j.state === 'running' && j.items.map((i) => i.id).join() === ids);
    if (active) return active;
    const { sent = {} } = await this.browser.storage.session.get('sent');
    const job = {
      id: crypto.randomUUID(),
      state: 'ready',
      created: Date.now(),
      items: messages.map((m) => {
        const mid = m.headerMessageId ?? '';
        const item = { id: m.id, subject: m.subject ?? '', mid, state: 'waiting' };
        return mid && sent[mid] && !again ? { ...item, ...sent[mid], state: 'sent', before: true } : item;
      }),
    };
    if (job.items.every((i) => i.state === 'sent')) job.state = 'done';
    const old = jobs.filter((j) => j.state !== 'running').sort((a, b) => b.created - a.created);
    await this.browser.storage.session.remove(old.slice(JOBS_KEPT - 1).map((j) => jobKey(j.id)));
    await this.#save(job);
    return job;
  }

  /** Send what has not arrived yet. Safe to call twice. Emails with an unclear outcome only on `retry`. */
  async run(id, retry = false) {
    if (this.#running.has(id)) return;
    this.#running.add(id);
    const alive = setInterval(() => void this.browser.runtime.getPlatformInfo(), KEEP_ALIVE_MS);
    try {
      const job = await this.get(id);
      if (!job) return;
      if (retry) for (const i of job.items) if (i.state === 'failed') Object.assign(i, { state: 'waiting', error: undefined });
      job.state = 'running';
      await this.#save(job);
      let stop = null;
      for (const item of job.items) {
        if (item.state !== 'waiting') continue;
        item.state = 'sending';
        await this.#save(job);
        try {
          Object.assign(item, await this.#send(item), { state: 'sent' });
          await this.#remember(item);
        } catch (e) {
          const code = e instanceof AblagoError ? e.code : 'unexpected';
          if (!(e instanceof AblagoError)) console.error('An Ablago:', e);
          Object.assign(item, { state: 'failed', error: code });
          if (STOPS_JOB.has(code)) stop = code;
        }
        await this.#save(job);
        if (stop) break;
      }
      if (stop) for (const i of job.items) if (i.state === 'waiting') Object.assign(i, { state: 'failed', error: stop });
      job.state = 'done';
      await this.#save(job);
    } finally {
      clearInterval(alive);
      this.#running.delete(id);
    }
  }

  async #send(item) {
    const { connection } = await this.browser.storage.local.get('connection');
    if (!connection) throw new AblagoError('not_connected');
    if (!(await this.browser.permissions.contains({ origins: [connection.pattern] }))) throw new AblagoError('permission');
    let raw;
    try {
      raw = await this.browser.messages.getRaw(item.id, { data_format: 'File' });
    } catch (e) {
      throw new AblagoError('message', e?.message);
    }
    const ablago = new Ablago(connection.address, { key: connection.key, fetch: this.fetch });
    const id = await ablago.sendMail(raw, fileName(item.subject));
    // It has arrived. Without the answer to this question only the link is missing.
    return ablago.mailState(id).catch(() => ({ isNew: true, link: null }));
  }

  /** One after the other, or two jobs overwrite each other's entries. */
  #remember({ mid, isNew, link }) {
    if (!mid) return undefined;
    return (this.#sentQueue = this.#sentQueue.then(async () => {
      const { sent = {} } = await this.browser.storage.session.get('sent');
      delete sent[mid];
      const entries = [...Object.entries(sent), [mid, { isNew, link }]].slice(-SENT_KEPT);
      await this.browser.storage.session.set({ sent: Object.fromEntries(entries) });
    }));
  }
}

/** All messages of a list; Thunderbird hands long selections out in pages. */
export async function allMessages(browser, list) {
  const messages = [...(list?.messages ?? [])];
  for (let id = list?.id; id; ) {
    const page = await browser.messages.continueList(id);
    messages.push(...page.messages);
    id = page.id;
  }
  return messages;
}

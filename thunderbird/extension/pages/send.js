/** The little window behind “To Ablago”: asks once, sends, says where the email is. */
import { allMessages, jobKey } from '../lib/jobs.js';
import { $, openLink, show, t, translate } from '../lib/page.js';

/** Above this number a slip of the mouse is worth a question. */
const ASK_ABOVE = 10;
const TO_SETTINGS = new Set(['disconnected', 'forbidden', 'not_connected', 'permission', 'redirect', 'no_ablago', 'unreachable']);

let current = null;

async function displayedMessages() {
  const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
  return tab ? allMessages(browser, await browser.messageDisplay.getDisplayedMessages(tab.id)) : [];
}

function toSettings() {
  void browser.runtime.openOptionsPage();
  window.close();
}

const create = (messages, again = false) =>
  browser.runtime.sendMessage({
    type: 'create',
    again,
    messages: messages.map(({ id, subject, headerMessageId }) => ({ id, subject, headerMessageId })),
  });

function run(retry = false) {
  return browser.runtime.sendMessage({ type: 'run', job: current.id, retry });
}

function itemText(item) {
  if (item.state === 'sent') return t(item.before ? 'item_before' : item.isNew ? 'item_sent' : 'item_filed');
  if (item.state === 'failed') return t(`error_${item.error}`);
  return t(item.state === 'sending' ? 'item_sending' : 'item_waiting');
}

function render(job) {
  current = job;
  const { items } = job;
  const single = items.length === 1 ? items[0] : null;
  const sent = items.filter((i) => i.state === 'sent');
  const failed = items.filter((i) => i.state === 'failed');
  const done = job.state === 'done';
  // One reason for several emails is said once above the list, not at every one of them.
  const sameReason = failed.length > 1 && new Set(failed.map((i) => i.error)).size === 1;
  const text = $('job-text');
  text.className = '';
  if (single) {
    $('job-title').textContent = done ? (single.state === 'sent' ? itemText(single) : t('send_failed')) : t('send_running');
    text.textContent = single.state === 'failed' ? itemText(single) : single.subject || t('no_subject');
  } else {
    $('job-title').textContent = done
      ? failed.length
        ? t('send_some', sent.length, items.length)
        : t('send_all', items.length)
      : t('send_progress', sent.length, items.length);
    text.textContent = done && sameReason ? t(`error_${failed[0].error}`) : '';
  }
  if (done) $('job-title').className = failed.length ? 'bad' : 'good';
  else $('job-title').className = '';
  text.hidden = !text.textContent;

  const list = $('job-list');
  list.hidden = Boolean(single);
  if (!single)
    list.replaceChildren(
      ...items.map((i) => {
        const li = document.createElement('li');
        const state = document.createElement('small');
        li.textContent = i.subject || t('no_subject');
        state.textContent = i.state === 'failed' && sameReason ? t('send_failed') : itemText(i);
        state.className = i.state === 'failed' ? 'bad' : i.state === 'sent' ? 'good' : 'quiet';
        li.append(state);
        return li;
      }),
    );

  const withLink = sent.find((i) => i.link);
  $('job-open').hidden = !done || !withLink;
  $('job-retry').hidden = !done || !failed.length;
  $('job-again').hidden = !done || !items.every((i) => i.before);
  $('job-settings').hidden = !done || !failed.some((i) => TO_SETTINGS.has(i.error));
  show('job');
}

async function start(job) {
  current = job;
  if (job.state !== 'ready') return render(job);
  const { consent } = await browser.storage.local.get('consent');
  const { connection } = await browser.storage.local.get('connection');
  const count = job.items.filter((i) => i.state === 'waiting').length;
  if (consent && count <= ASK_ABOVE) {
    render(job);
    return run();
  }
  $('confirm-title').textContent = count === 1 ? t('confirm_one') : t('confirm_many', count);
  $('confirm-text').textContent = t('confirm_text', connection.address);
  show('confirm');
  $('confirm-send').focus();
}

async function begin() {
  translate();
  const { connection } = await browser.storage.local.get('connection');
  if (!connection) return show('connect');
  const id = new URLSearchParams(location.search).get('job');
  let job;
  if (id) job = (await browser.storage.session.get(jobKey(id)))[jobKey(id)];
  else {
    const messages = await displayedMessages();
    if (messages.length) job = await create(messages);
  }
  return job ? start(job) : show('none');
}

browser.storage.session.onChanged.addListener((changes) => {
  const job = current && changes[jobKey(current.id)]?.newValue;
  if (job && job.state !== 'ready') render(job);
});

$('to-settings').addEventListener('click', toSettings);
$('job-settings').addEventListener('click', toSettings);
$('confirm-cancel').addEventListener('click', () => window.close());
$('confirm-send').addEventListener('click', async () => {
  await browser.storage.local.set({ consent: true });
  render(current);
  await run();
});
$('job-open').addEventListener('click', () => {
  // One email: straight to it. Several: to the first one, New post is next to it.
  void openLink(current.items.find((i) => i.state === 'sent' && i.link).link);
  window.close();
});
$('job-retry').addEventListener('click', () => void run(true));
$('job-again').addEventListener('click', async () => {
  current = await create(
    current.items.map((i) => ({ id: i.id, subject: i.subject, headerMessageId: i.mid })),
    true,
  );
  render(current);
  await run();
});

void begin();

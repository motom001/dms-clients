/** Background page: menu entry, sending jobs, settings right after the installation. */
import { Jobs, allMessages } from './lib/jobs.js';

const jobs = new Jobs(browser);
const recovered = jobs.recover();

// Created on every start: an entry that already exists only reports an error, which reading lastError settles.
browser.menus.create({ id: 'send', title: browser.i18n.getMessage('button'), contexts: ['message_list'] }, () => void browser.runtime.lastError);

browser.menus.onClicked.addListener(async (info) => {
  if (info.menuItemId !== 'send') return;
  const messages = await allMessages(browser, info.selectedMessages);
  if (!messages.length) return;
  await recovered;
  const job = await jobs.create(messages);
  await browser.windows.create({ type: 'popup', url: `pages/send.html?job=${job.id}`, width: 480, height: 420 });
});

browser.runtime.onMessage.addListener((message) => {
  if (message?.type === 'create') return recovered.then(() => jobs.create(message.messages, message.again === true));
  if (message?.type === 'run') {
    void recovered.then(() => jobs.run(message.job, message.retry === true));
    return Promise.resolve(true);
  }
  return undefined;
});

browser.runtime.onInstalled.addListener(({ reason }) => {
  if (reason === 'install') void browser.runtime.openOptionsPage();
});

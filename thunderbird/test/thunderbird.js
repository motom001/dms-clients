/**
 * The whole way in a real Thunderbird against a real Ablago: install, pair by code, send with the button, send several
 * with the right click, compare what arrived byte by byte. CI runs it (workflow “Thunderbird”); by hand:
 *
 *   ABLAGO_URL=http://127.0.0.1:18091 ABLAGO_COOKIE='name=value' node test/thunderbird.js <thunderbird> <xpi> [folder for pictures]
 *
 * Drives Thunderbird over its Marionette port (plain JSON over TCP), so no driver has to be installed. Thunderbird
 * gets a fresh profile that is deleted afterwards.
 */
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { connect } from 'node:net';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';

const [binary, xpi, pictures] = process.argv.slice(2);
const { ABLAGO_URL: url, ABLAGO_COOKIE: cookie } = process.env;
if (!binary || !xpi || !url || !cookie) throw new Error('usage: see the top of this file');
const PORT = 28_280;

/* ---------- Ablago, as the person in the browser ---------- */

const ablago = async (method, path, json) => {
  const r = await fetch(`${url}${path}`, {
    method,
    headers: { cookie, 'x-dms': '1', ...(json && { 'content-type': 'application/json' }) },
    body: json && JSON.stringify(json),
  });
  assert.ok(r.ok, `${method} ${path}: ${r.status}`);
  return r;
};

/* ---------- Thunderbird ---------- */

const attachment = Buffer.from('Zählerstand 4711, erfunden.\n').toString('base64');
const mail = (n) =>
  [
    'From: Stadtwerke Musterstadt <rechnung@example.org>',
    'To: Lena Beispiel <lena@example.org>',
    `Subject: Rechnung ${n}`,
    'Date: Tue, 15 Dec 2026 09:00:00 +0100',
    `Message-ID: <rechnung-${n}@example.org>`,
    'MIME-Version: 1.0',
    'Content-Type: multipart/mixed; boundary="teil"',
    '',
    '--teil',
    'Content-Type: text/plain; charset=utf-8',
    'Content-Transfer-Encoding: 8bit',
    '',
    `Hallo Lena, anbei Rechnung ${n}.`,
    '--teil',
    'Content-Type: text/plain; charset=utf-8; name="Beleg.txt"',
    'Content-Disposition: attachment; filename="Beleg.txt"',
    'Content-Transfer-Encoding: base64',
    '',
    attachment,
    '--teil--',
    '',
  ].join('\r\n');

const profile = mkdtempSync(join(tmpdir(), 'thunderbird-'));
writeFileSync(
  join(profile, 'user.js'),
  Object.entries({
    'marionette.port': PORT,
    'app.donation.eoy.version.viewed': 999,
    'app.update.auto': false,
    'browser.shell.checkDefaultBrowser': false,
    'datareporting.policy.dataSubmissionEnabled': false,
    'mail.provider.suppress_dialog_on_startup': true,
    'mail.shell.checkDefaultClient': false,
    'mail.spotlight.firstRunDone': true,
    'mail.winsearch.firstRunDone': true,
    'mailnews.start_page.enabled': false,
    'mailnews.start_page_override.mstone': 'ignore',
    // On a virtual screen no window is ever active, and Thunderbird would close every menu right away.
    'ui.popup.disable_autohide': true,
    // The question “allow access to this address?” is Thunderbird's own; answer it with yes.
    'extensions.webextOptionalPermissionPrompts': false,
  })
    .map(([k, v]) => `user_pref(${JSON.stringify(k)}, ${JSON.stringify(v)});\n`)
    .join(''),
);
const thunderbird = spawn(binary, ['--profile', profile, '--no-remote', '--marionette', '--remote-allow-system-access'], { stdio: ['ignore', 'inherit', 'inherit'] });

class Marionette {
  #buffer = Buffer.alloc(0);
  #open = new Map();
  #id = 0;

  async connect() {
    for (let i = 0; ; i++) {
      try {
        this.socket = await new Promise((ok, no) => {
          const s = connect(PORT, '127.0.0.1', () => ok(s)).once('error', no);
        });
        break;
      } catch (e) {
        if (i > 120) throw e;
        await sleep(500);
      }
    }
    this.socket.on('data', (d) => this.#read(d));
    await this.send('WebDriver:NewSession', { capabilities: { alwaysMatch: { acceptInsecureCerts: false } } });
    await this.send('Marionette:SetContext', { value: 'chrome' });
    await this.send('WebDriver:SetTimeouts', { script: 60_000 });
  }

  #read(data) {
    this.#buffer = Buffer.concat([this.#buffer, data]);
    for (;;) {
      const colon = this.#buffer.indexOf(':');
      if (colon < 0) return;
      const length = Number(this.#buffer.subarray(0, colon));
      if (this.#buffer.length < colon + 1 + length) return;
      const message = JSON.parse(this.#buffer.subarray(colon + 1, colon + 1 + length));
      this.#buffer = this.#buffer.subarray(colon + 1 + length);
      if (!Array.isArray(message)) continue; // greeting
      const [, id, error, result] = message;
      const { ok, no, name } = this.#open.get(id);
      this.#open.delete(id);
      if (error) no(new Error(`${name}: ${error.error}: ${error.message}\n${error.stacktrace ?? ''}`));
      else ok(result);
    }
  }

  send(name, params = {}) {
    const id = ++this.#id;
    const text = JSON.stringify([0, id, name, params]);
    return new Promise((ok, no) => {
      this.#open.set(id, { ok, no, name });
      this.socket.write(`${Buffer.byteLength(text)}:${text}`);
    });
  }

  /** Run a function inside Thunderbird itself, with its helpers in `tb`. */
  async run(fn, ...args) {
    const script = `const done = arguments[arguments.length - 1]; const args = Array.from(arguments).slice(0, -1);
      const tb = (${helpers})(); (async () => (${fn})(tb, ...args))().then((v) => done({ v }), (e) => done({ e: String(e) + "\\n" + (e?.stack ?? "") }));`;
    const { value } = await this.send('WebDriver:ExecuteAsyncScript', { script, args, newSandbox: true, sandbox: 'system' });
    if (value.e) throw new Error(value.e);
    return value.v;
  }
}

/** Runs inside Thunderbird. */
function helpers() {
  /** Runs next to the extension page, once per call. Fixed text; what to do comes as a message. */
  const FRAME = `addMessageListener('test:run', function run({ data }) {
    removeMessageListener('test:run', run);
    const { document, windowUtils } = content;
    let answer = true;
    if (data.action === 'text') answer = document.body.innerText;
    if (data.action === 'fill') document.querySelector(data.selector).value = data.value;
    if (data.action === 'click') {
      // The way a person clicks: with the right to ask for permissions.
      const input = windowUtils.setHandlingUserInput(true);
      try { document.querySelector(data.selector).click(); } finally { input.destruct(); }
    }
    sendAsyncMessage('test:done', answer);
  });`;
  const windows = () => [...Services.wm.getEnumerator(null)];
  /** All documents of the interface, including the frames for folders, list and message. */
  const documents = (doc) => [doc, ...[...doc.querySelectorAll('browser, iframe')].flatMap((b) => (b.contentDocument ? documents(b.contentDocument) : []))];
  const all = (selector) => windows().flatMap((w) => documents(w.document).flatMap((d) => [...d.querySelectorAll(selector)]));
  const main = () => Services.wm.getMostRecentWindow('mail:3pane');
  const page = (part) => all('browser').find((b) => b.currentURI?.spec.startsWith('moz-extension:') && b.currentURI.spec.includes(part));
  /** Reads or operates an extension page, which lives in another process. `what`: action, selector, value. */
  const inPage = (part, what) => {
    const manager = page(part)?.messageManager;
    if (!manager) return null;
    return new Promise((ok) => {
      const heard = ({ data }) => finish(data);
      const timer = main().setTimeout(() => finish(null), 3000);
      const finish = (answer) => {
        manager.removeMessageListener('test:done', heard);
        main().clearTimeout(timer);
        ok(answer);
      };
      manager.addMessageListener('test:done', heard);
      manager.loadFrameScript(`data:application/javascript;charset=utf-8,${encodeURIComponent(FRAME)}`, false);
      manager.sendAsyncMessage('test:run', what);
    });
  };
  return { all, main, page, inPage, windows };
}

const m = new Marionette();

async function until(what, fn, seconds = 30) {
  let last;
  for (const end = Date.now() + seconds * 1000; Date.now() < end; await sleep(300)) {
    last = await fn();
    if (last) return last;
  }
  throw new Error(`Waited ${seconds} s for: ${what}`);
}
const step = (text) => console.log(`✓ ${text}`);
let shots = 0;
async function picture(name) {
  if (!pictures) return;
  mkdirSync(pictures, { recursive: true });
  const shot = spawn('import', ['-window', 'root', join(pictures, `${++shots}-${name}.png`)], { stdio: 'inherit' });
  await new Promise((ok) => shot.once('close', ok).once('error', ok));
}
/** Visible text of an extension page. */
const text = (part) => m.run((tb, p) => tb.inPage(p, { action: 'text' }), part).then((t) => t ?? '');
const waitText = (part, wanted, seconds) =>
  until(`“${wanted}” in ${part}`, async () => (await text(part)).includes(wanted), seconds).catch(async (e) => {
    throw new Error(`${e.message}; the page says: ${await text(part)}`);
  });
const click = (part, selector) => m.run((tb, p, s) => tb.inPage(p, { action: 'click', selector: s }), part, selector);

try {
  await m.connect();
  await until('main window', () => m.run((tb) => Boolean(tb.main()?.gTabmail?.currentAbout3Pane?.threadTree)), 60);
  console.log(await m.run(() => `Thunderbird ${Services.appinfo.version}, ${Services.locale.appLocaleAsBCP47}`));

  await m.run(async (tb, mails) => {
    const { MailServices } = ChromeUtils.importESModule('resource:///modules/MailServices.sys.mjs');
    const account = MailServices.accounts.accounts.find((a) => a.incomingServer.type === 'none') ?? MailServices.accounts.createLocalMailAccount();
    const root = (account ?? MailServices.accounts.localFoldersServer).incomingServer?.rootFolder ?? MailServices.accounts.localFoldersServer.rootFolder;
    root.QueryInterface(Ci.nsIMsgLocalMailFolder);
    const folder = root.createLocalSubfolder('Probe').QueryInterface(Ci.nsIMsgLocalMailFolder);
    for (const text of mails) folder.addMessage(text);
    tb.main().gTabmail.currentAbout3Pane.displayFolder(folder.URI);
  }, [1, 2, 3].map((n) => Buffer.from(mail(n)).toString('latin1')));
  await until('three emails in the list', () => m.run((tb) => tb.main().gTabmail.currentAbout3Pane.gDBView?.rowCount === 3));
  step('three emails with attachments in a local folder');

  await m.send('Addon:Install', { path: resolve(xpi), temporary: true });
  await waitText('settings.html', 'Adresse deines Ablago');
  await picture('einstellungen');
  step('installed; the settings open by themselves');

  await m.run((tb, value) => tb.inPage('settings.html', { action: 'fill', selector: '#address-input', value }), `${url}/`);
  await click('settings.html', '#address-submit');
  const code = await until('the code', async () => /[A-Z2-9]{4}-[A-Z2-9]{4}/.exec(await text('settings.html'))?.[0]);
  await picture('code');
  assert.equal((await (await ablago('POST', '/api/konto/geraete/koppeln/pruefen', { code })).json()).recht, 'einliefern');
  await ablago('POST', '/api/konto/geraete/koppeln', { code, erlauben: true });
  await waitText('settings.html', 'Thunderbird ist verbunden');
  await picture('verbunden');
  step('paired by code over http://');

  await m.run((tb) => {
    const { gTabmail } = tb.main();
    gTabmail.switchToTab(0);
    gTabmail.currentAbout3Pane.threadTree.selectedIndex = 0;
  });
  const button = '[id$="messageDisplayAction-toolbarbutton"]';
  await until('the button at the email', () => m.run((tb, s) => tb.all(s).some((b) => b.getBoundingClientRect().width > 0), button));
  const subject = await m.run((tb) => tb.main().gTabmail.currentAbout3Pane.gDBView.hdrForFirstSelectedMessage.mime2DecodedSubject);
  await sleep(1000);
  const press = () => m.run((tb, s) => void tb.all(s).find((b) => b.getBoundingClientRect().width > 0).click(), button);
  await press();
  await waitText('send.html', 'sonst nirgendwohin');
  await picture('erste-frage');
  await click('send.html', '#confirm-send');
  await waitText('send.html', 'Liegt in Neue Post');
  await picture('liegt-in-neue-post');
  step(`sent “${subject}” with the button`);

  const { items, connection } = await m.run(async () => {
    const { extension } = WebExtensionPolicy.getByID('app.ablago.clients.thunderbird@ablago.app');
    const { ExtensionStorageIDB } = ChromeUtils.importESModule('resource://gre/modules/ExtensionStorageIDB.sys.mjs');
    const { extensionStorageSession } = ChromeUtils.importESModule('resource://gre/modules/ExtensionStorage.sys.mjs');
    const db = await ExtensionStorageIDB.open(ExtensionStorageIDB.getStoragePrincipal(extension));
    const { connection } = await db.get('connection');
    const session = extensionStorageSession.get(extension, null);
    const job = Object.entries(session).find(([k]) => k.startsWith('job:'))[1];
    // Keep the data (second argument): reading it here must not empty the extension's own storage.
    return { items: (job.deserialize ? job.deserialize(globalThis, true) : job).items, connection };
  });
  assert.equal(connection.address, url);
  const post = await (await ablago('GET', `/api/mappen/${items[0].link.split('/').pop()}`)).json();
  assert.equal(post.mappe.titel, subject);
  const names = post.dokumente.map((d) => d.name);
  assert.ok(names.includes('Beleg.txt'), names.join());
  const original = post.dokumente.find((d) => d.originalEmail);
  const arrived = Buffer.from(await (await ablago('GET', `/api/dokumente/${original.id}/inhalt?download=1`)).arrayBuffer());
  assert.equal(arrived.toString().replaceAll('\r\n', '\n').trim(), mail(subject.split(' ')[1]).replaceAll('\r\n', '\n').trim());
  step(`in Ablago: ${names.join(', ')}; the original email is complete`);

  // Close the panel, press again: nothing is sent twice.
  await m.run((tb) => tb.all('panel').forEach((p) => p.state === 'open' && p.hidePopup()));
  await until('the panel to close', async () => !(await m.run((tb) => Boolean(tb.page('send.html')))));
  await press();
  await waitText('send.html', 'Schon geschickt');
  step('a second click does not send it again');
  await m.run((tb) => tb.all('panel').forEach((p) => p.state === 'open' && p.hidePopup()));
  await until('the panel to close', async () => !(await m.run((tb) => Boolean(tb.page('send.html')))));

  await m.run((tb) => {
    const list = tb.main().gTabmail.currentAbout3Pane;
    list.threadTree.selectedIndices = [0, 1, 2];
    const row = list.threadTree.getRowAtIndex(1);
    const { left, top } = row.getBoundingClientRect();
    const at = { clientX: left + 80, clientY: top + 8, screenX: list.mozInnerScreenX + left + 80, screenY: list.mozInnerScreenY + top + 8 };
    row.dispatchEvent(new list.MouseEvent('contextmenu', { bubbles: true, cancelable: true, composed: true, button: 2, ...at }));
  });
  const entry = 'menuitem[id*="ablago"][id$="-menuitem-_send"]';
  await until('the menu entry', () => m.run((tb, s) => tb.all(s).some((i) => i.closest('menupopup')?.state === 'open'), entry)).catch(async (e) => {
    const menus = await m.run((tb) =>
      tb.all('menupopup').filter((p) => p.state !== 'closed' || p.id === 'mailContext' || p.querySelector('[id*="ablago"]')).map((p) => `${p.id} ${p.state}: ${[...p.children].map((c) => c.id)}`),
    );
    throw new Error(`${e.message}; menus: ${menus.join('\n')}`);
  });
  await picture('rechtsklick');
  await m.run((tb, s) => {
    const item = tb.all(s).find((i) => i.closest('menupopup')?.state === 'open');
    item.closest('menupopup').activateItem(item);
  }, entry);
  await waitText('send.html', '3 E-Mails geschickt');
  await picture('mehrere');
  assert.equal((await text('send.html')).match(/Schon geschickt/g)?.length, 1);
  assert.equal((await text('send.html')).match(/Liegt in Neue Post/g)?.length, 2);
  step('sent several with the right click; the one already sent stays one');
} catch (e) {
  await picture('fehler').catch(() => {});
  console.error(e);
  process.exitCode = 1;
} finally {
  thunderbird.kill();
  await Promise.race([new Promise((ok) => thunderbird.once('exit', ok)), sleep(5000)]);
  m.socket?.destroy();
  rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
}

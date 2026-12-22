/** Settings: the address of Ablago, then pairing by code. The key is fetched by itself and never shown. */
import { Ablago, AblagoError, normalizeAddress, originPattern } from '../lib/ablago.js';
import { $, openLink, show, t, translate } from '../lib/page.js';

let timer;

const errorText = (e) => t(`error_${e instanceof AblagoError ? e.code : 'unexpected'}`);

function askAddress(address = '', error = '', notice = '') {
  clearTimeout(timer);
  $('address-notice').textContent = notice;
  $('address-notice').hidden = !notice;
  $('address-input').value = address;
  $('address-error').textContent = error;
  $('address-error').hidden = !error;
  $('address-submit').disabled = false;
  show('address');
  $('address-input').focus();
}

async function showConnected(connection) {
  $('connected-address').textContent = connection.address;
  const allowed = await browser.permissions.contains({ origins: [connection.pattern] });
  $('connected-error').textContent = allowed ? '' : t('error_permission');
  $('connected-error').hidden = allowed;
  $('allow').hidden = allowed;
  show('connected');
}

/** An answer that does not come through once (wifi gone for a moment) is no reason to start over. */
async function poll(pairing) {
  const { pairing: still } = await browser.storage.session.get('pairing');
  if (still?.secret !== pairing.secret) return;
  let answer = { state: 'waiting' };
  try {
    answer = await new Ablago(pairing.address).collectKey(pairing.secret);
    $('code-state').textContent = t('settings_waiting');
  } catch (e) {
    $('code-state').textContent = errorText(e);
  }
  if (answer.state === 'waiting' && Date.now() > pairing.until) answer = { state: 'expired' };
  if (answer.state === 'waiting') {
    timer = setTimeout(() => void poll(pairing), pairing.interval * 1000);
    return;
  }
  if (answer.state === 'allowed') {
    const connection = { address: pairing.address, pattern: originPattern(pairing.address), key: answer.key };
    await browser.storage.local.set({ connection });
    await browser.storage.session.remove(['pairing', 'sent']);
    await showConnected(connection);
    return;
  }
  await browser.storage.session.remove('pairing');
  askAddress(pairing.address, t(answer.state === 'declined' ? 'settings_declined' : 'settings_expired'));
}

function showCode(pairing) {
  $('code-value').textContent = pairing.code;
  $('code-state').textContent = t('settings_waiting');
  $('code-open').onclick = () => void openLink(`${pairing.address}/profil/meine-geraete/verbinden/thunderbird`);
  show('code');
  timer = setTimeout(() => void poll(pairing), pairing.interval * 1000);
}

$('address-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const input = $('address-input').value;
  $('address-submit').disabled = true;
  try {
    const address = normalizeAddress(input);
    // First thing after the click, before any other await: Thunderbird only asks in answer to a click.
    if (!(await browser.permissions.request({ origins: [originPattern(address)] }))) throw new AblagoError('permission');
    const pairing = { address, ...(await new Ablago(address).requestCode()) };
    await browser.storage.session.set({ pairing });
    showCode(pairing);
  } catch (e) {
    askAddress(input, errorText(e));
  }
});

$('code-cancel').addEventListener('click', async () => {
  const { pairing } = await browser.storage.session.get('pairing');
  await browser.storage.session.remove('pairing');
  askAddress(pairing?.address);
});

$('allow').addEventListener('click', async () => {
  const pattern = originPattern($('connected-address').textContent);
  await browser.permissions.request({ origins: [pattern] });
  await begin();
});

$('disconnect').addEventListener('click', async () => {
  const { connection } = await browser.storage.local.get('connection');
  await browser.storage.local.remove(['connection', 'consent']);
  await browser.storage.session.remove('sent');
  if (connection) await browser.permissions.remove({ origins: [connection.pattern] });
  askAddress(connection?.address, '', t('settings_disconnected'));
});

async function begin() {
  const { connection } = await browser.storage.local.get('connection');
  if (connection) return showConnected(connection);
  const { pairing } = await browser.storage.session.get('pairing');
  if (pairing && pairing.until > Date.now()) return showCode(pairing);
  return askAddress(pairing?.address);
}

translate();
void begin();

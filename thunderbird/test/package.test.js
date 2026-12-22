/** What the review at addons.thunderbird.net and the rules for clients ask for. */
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { relative } from 'node:path';
import { it } from 'node:test';
import { fileURLToPath } from 'node:url';

const root = new URL('../extension/', import.meta.url);
const read = (name) => readFileSync(new URL(name, root), 'utf8');
const files = readdirSync(root, { recursive: true, withFileTypes: true })
  .filter((f) => f.isFile())
  .map((f) => relative(fileURLToPath(root), `${f.parentPath}/${f.name}`));
const manifest = JSON.parse(read('manifest.json'));
const locales = { de: JSON.parse(read('_locales/de/messages.json')), en: JSON.parse(read('_locales/en/messages.json')) };
const code = files.filter((f) => /\.(js|html)$/.test(f)).map((f) => [f, read(f)]);

it('has one version', () => {
  const { version } = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'));
  assert.equal(manifest.version, version);
  assert.match(readFileSync(new URL('../CHANGELOG.md', import.meta.url), 'utf8'), new RegExp(`^## ${version.replaceAll('.', '\\.')}$`, 'm'));
});

it('asks for as little as possible', () => {
  assert.deepEqual(manifest.permissions, ['messagesRead', 'menus', 'storage']);
  assert.equal(manifest.host_permissions, undefined, 'access to an address only when pairing');
  // Without its own policy, Thunderbird turns every http:// request into https:// (Manifest V3).
  assert.ok(!manifest.content_security_policy.extension_pages.includes('upgrade-insecure-requests'));
});

it('has every text in German and English, and none too many', () => {
  assert.deepEqual(Object.keys(locales.de), Object.keys(locales.en));
  const all = code.map(([, text]) => text).join('\n') + read('manifest.json');
  const errors = [...read('lib/ablago.js').matchAll(/AblagoError\((?:body \? )?'(\w+)'/g), ...read('lib/jobs.js').matchAll(/AblagoError\('(\w+)'/g)].map((m) => m[1]);
  for (const e of [...errors, 'disconnected', 'forbidden', 'too_large', 'unreadable', 'limit', 'unclear', 'unavailable', 'unexpected'])
    assert.ok(locales.de[`error_${e}`], `error_${e}`);
  for (const [, key] of all.matchAll(/data-i18n="(\w+)"|__MSG_(\w+)__/g)) if (key) assert.ok(locales.de[key], key);
  for (const key of Object.keys(locales.de)) if (!key.startsWith('error_')) assert.ok(all.includes(key), `unused: ${key}`);
  for (const [key, { message, placeholders = {} }] of Object.entries(locales.en))
    assert.deepEqual(Object.keys(placeholders), Object.keys(locales.de[key].placeholders ?? {}), `${key}: ${message}`);
});

it('loads no code from elsewhere and names no other server', () => {
  for (const [name, text] of code) {
    assert.doesNotMatch(text, /\beval\(|new Function|innerHTML|insertAdjacentHTML|document\.write/, name);
    for (const [url] of text.matchAll(/https?:\/\/[a-z][\w.-]*/g)) assert.equal(url, 'https://ablago.home.arpa', `${name}: ${url}`);
  }
});

it('ships every file it refers to', () => {
  for (const [name, text] of code) {
    const refs = [...text.matchAll(/(?:src|href)="([^"]+)"/g), ...text.matchAll(/from '(\.[^']+)'/g)].map((m) => m[1]);
    for (const ref of refs) assert.ok(files.includes(new URL(ref, `file:///${name}`).pathname.slice(1)), `${name} → ${ref}`);
  }
  for (const f of [manifest.icons[16], manifest.background.scripts[0], manifest.options_ui.page, manifest.message_display_action.default_popup])
    assert.ok(files.includes(f), f);
});

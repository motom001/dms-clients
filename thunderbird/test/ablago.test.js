import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { after, before, beforeEach, describe, it } from 'node:test';
import { Ablago, fileName, linkTo, normalizeAddress, originPattern } from '../extension/lib/ablago.js';

const code = (c) => (e) => e.name === 'AblagoError' && e.code === c;

describe('address, name and link', () => {
  it('normalizes what people paste', () => {
    assert.equal(normalizeAddress(' https://ablago.home.arpa/ '), 'https://ablago.home.arpa');
    assert.equal(normalizeAddress('http://192.0.2.10:8080/profil/meine-geraete'), 'http://192.0.2.10:8080');
    assert.equal(normalizeAddress('HTTPS://DMS.example.org/dms/ablage/x?y#z'), 'https://dms.example.org/dms');
    for (const bad of ['', 'ablago.home.arpa', 'ftp://dms.example.org', 'https://', 'https://lena:pw@dms.example.org'])
      assert.throws(() => normalizeAddress(bad), code('address'), bad);
  });

  it('asks for exactly one host', () => {
    assert.equal(originPattern('http://192.0.2.10:8080'), 'http://192.0.2.10/*');
    assert.equal(originPattern('https://dms.example.org/dms'), 'https://dms.example.org/*');
  });

  it('turns a subject into a file name', () => {
    assert.equal(fileName('Rechnung 12/2026: "Strom"\r\n'), 'Rechnung 12 2026 Strom.eml');
    assert.equal(fileName(''), 'E-Mail.eml');
    assert.equal(fileName(undefined), 'E-Mail.eml');
    assert.equal(fileName('😀'.repeat(200)), `${'😀'.repeat(120)}.eml`);
  });

  it('only links into Ablago', () => {
    assert.equal(linkTo('https://dms.example.org', '/ablage/a/b'), 'https://dms.example.org/ablage/a/b');
    for (const bad of ['//evil.example', '/\\evil.example', 'https://evil.example', '@evil.example', '.evil.example', null])
      assert.equal(linkTo('https://dms.example.org', bad), null, String(bad));
  });
});

describe('API against a small server', () => {
  let server;
  let address;
  let answer;
  let seen;
  before(async () => {
    server = createServer((req, res) => {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => {
        seen.push({ method: req.method, url: req.url, headers: req.headers, body: Buffer.concat(chunks) });
        const { status, json, headers = {} } = answer(req);
        res.writeHead(status, { 'content-type': 'application/json', ...headers });
        res.end(typeof json === 'string' ? json : JSON.stringify(json ?? {}));
      });
    });
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    address = `http://127.0.0.1:${server.address().port}`;
  });
  after(() => server.close());
  beforeEach(() => {
    seen = [];
  });

  it('pairs: asks for a code without a key, waits, collects', async () => {
    const a = new Ablago(address);
    answer = () => ({ status: 201, json: { code: 'K7PX-3MNA', abholen: 'secret', gueltigBis: '2026-12-22T12:00:00.000Z', intervall: 3 } });
    assert.deepEqual(await a.requestCode(), { code: 'K7PX-3MNA', secret: 'secret', until: Date.parse('2026-12-22T12:00:00Z'), interval: 3 });
    assert.deepEqual(JSON.parse(seen[0].body), { art: 'thunderbird' });
    assert.equal(seen[0].headers.authorization, undefined);
    for (const [status, json, expected] of [
      [202, { stand: 'wartet' }, { state: 'waiting' }],
      [403, { stand: 'abgelehnt' }, { state: 'declined' }],
      [410, {}, { state: 'expired' }],
      [200, { stand: 'erlaubt', schluessel: 'dms_test' }, { state: 'allowed', key: 'dms_test' }],
    ]) {
      answer = () => ({ status, json });
      assert.deepEqual(await a.collectKey('secret'), expected);
    }
    // A 403 of something in between is not a "no" of the person.
    answer = () => ({ status: 403, json: '<html>' });
    await assert.rejects(a.collectKey('secret'), code('unavailable'));
  });

  it('recognizes what is not a current Ablago', async () => {
    const a = new Ablago(address);
    for (const [status, json, expected] of [
      [200, '<html>', 'no_ablago'],
      [404, {}, 'no_ablago'],
      [401, {}, 'no_ablago'],
      [429, {}, 'pairing_limit'],
      [503, {}, 'unavailable'],
    ]) {
      answer = () => ({ status, json });
      await assert.rejects(a.requestCode(), code(expected), String(status));
    }
    await assert.rejects(new Ablago('http://127.0.0.1:1').requestCode(), code('unreachable'));
  });

  it('delivers the bytes unchanged and asks where the email is', async () => {
    const a = new Ablago(address, { key: 'dms_test' });
    const bytes = Buffer.from([0x53, 0x3a, 0x20, 0xe4, 0xff, 0x00, 0x0d, 0x0a]);
    answer = () => ({ status: 201, json: { id: 'p1' } });
    assert.equal(await a.sendMail(new Blob([bytes]), 'Müll & Co.eml'), 'p1');
    assert.deepEqual(seen[0].body, bytes);
    assert.equal(seen[0].headers.authorization, 'Bearer dms_test');
    assert.equal(seen[0].headers['content-type'], 'application/octet-stream');
    assert.equal(new URL(seen[0].url, address).searchParams.get('name'), 'Müll & Co.eml');
    answer = () => ({ status: 200, json: { id: 'p1', titel: 'x', neu: true, link: '/ablage/post/p1' } });
    assert.deepEqual(await a.mailState('p1'), { isNew: true, link: `${address}/ablage/post/p1` });
  });

  it('never follows a redirect with email and key', async () => {
    const a = new Ablago(address, { key: 'dms_test' });
    answer = () => ({ status: 307, headers: { location: `${address}/elsewhere` } });
    await assert.rejects(a.sendMail(new Blob(['x']), 'x.eml'), code('redirect'));
    assert.equal(seen.length, 1);
  });

  it('names the reason of a refusal', async () => {
    const a = new Ablago(address, { key: 'dms_test' });
    const reasons = { 401: 'disconnected', 403: 'forbidden', 404: 'no_ablago', 413: 'too_large', 422: 'unreadable', 429: 'limit', 500: 'unavailable', 418: 'unexpected' };
    for (const [status, expected] of Object.entries(reasons)) {
      answer = () => ({ status: Number(status) });
      await assert.rejects(a.sendMail(new Blob(['x']), 'x.eml'), code(expected), status);
    }
  });
});

/**
 * Connection to Ablago through its public API v1. No Thunderbird API in here, so `node --test` covers it.
 *
 * Only four calls exist (Ablago 0.355.0 or later, motom001/dms#1921):
 * - `POST /api/v1/geraete/koppeln` and `POST /api/v1/geraete/koppeln/abholen`: pairing by code, without a key
 * - `POST /api/v1/post/maildatei` and `GET /api/v1/post/maildatei/{id}`: deliver an email, ask where it is
 *
 * Failures are {@link AblagoError}s with a fixed `code`; the texts are in `_locales` under `error_<code>`.
 */

const SHORT_MS = 15_000;
/** Large attachments over a slow line at home: up to 100 MB. */
const UPLOAD_MS = 10 * 60_000;
const NAME_MAX = 120;

export class AblagoError extends Error {
  /** @param {string} code @param {string} [detail] technical detail, never the key */
  constructor(code, detail) {
    super(detail ? `${code}: ${detail}` : code);
    this.name = 'AblagoError';
    this.code = code;
  }
}

/** Address as entered → origin and path, without a trailing slash or a copied path of the interface. */
export function normalizeAddress(input) {
  const text = String(input ?? '').trim();
  if (!/^https?:\/\//i.test(text)) throw new AblagoError('address', 'no http:// or https://');
  let url;
  try {
    url = new URL(text);
  } catch {
    throw new AblagoError('address', 'not a URL');
  }
  if (url.username || url.password) throw new AblagoError('address', 'credentials in the address');
  const path = url.pathname.replace(/\/(api|ablage|profil|werkbank)(\/.*)?$/, '').replace(/\/+$/, '');
  return `${url.origin}${path}`;
}

/** Match pattern for the host permission: this one host only. Patterns cannot name a port. */
export function originPattern(address) {
  const url = new URL(address);
  return `${url.protocol}//${url.hostname}/*`;
}

/** Name of the file in Ablago, from the subject. */
export function fileName(subject) {
  const name = String(subject ?? '')
    .replace(/[\p{Cc}\p{Cf}\\/:*?"<>|]+/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  return `${Array.from(name).slice(0, NAME_MAX).join('').trim() || 'E-Mail'}.eml`;
}

/** Link to the post. Ablago answers with a path; anything that would leave its address is dropped. */
export function linkTo(address, path) {
  if (typeof path !== 'string' || !/^\/(?![/\\])/.test(path)) return null;
  const link = `${address}${path}`;
  return URL.canParse(link) && new URL(link).origin === new URL(address).origin ? link : null;
}

export class Ablago {
  /** @param {string} address normalized @param {{ key?: string, fetch?: typeof fetch }} [options] */
  constructor(address, { key, fetch: doFetch = (...a) => fetch(...a) } = {}) {
    this.address = address;
    this.key = key;
    this.doFetch = doFetch;
  }

  async #request(method, path, { json, body, timeout = SHORT_MS } = {}) {
    const headers = { accept: 'application/json' };
    if (this.key) headers.authorization = `Bearer ${this.key}`;
    if (json) headers['content-type'] = 'application/json';
    if (body) headers['content-type'] = 'application/octet-stream';
    let response;
    let data = null;
    try {
      response = await this.doFetch(`${this.address}/api/v1${path}`, {
        method,
        headers,
        body: json ? JSON.stringify(json) : body,
        credentials: 'omit',
        cache: 'no-store',
        referrerPolicy: 'no-referrer',
        // Never follow: the email and the key go to the confirmed address only.
        redirect: 'manual',
        signal: AbortSignal.timeout(timeout),
      });
      if (response.type !== 'opaqueredirect') data = await response.text();
    } catch (e) {
      // While sending, nobody knows whether the email arrived.
      if (e?.name === 'TimeoutError') throw new AblagoError(body ? 'unclear' : 'unreachable', 'timeout');
      throw new AblagoError('unreachable', e?.message);
    }
    if (response.type === 'opaqueredirect' || (response.status >= 300 && response.status < 400)) throw new AblagoError('redirect');
    try {
      data = JSON.parse(data);
    } catch {
      data = null;
    }
    return { status: response.status, data };
  }

  /** Ask for a code to show. */
  async requestCode() {
    const { status, data } = await this.#request('POST', '/geraete/koppeln', { json: { art: 'thunderbird' } });
    if (status === 429) throw new AblagoError('pairing_limit');
    if (status >= 500) throw new AblagoError('unavailable', `HTTP ${status}`);
    if (status !== 201 || typeof data?.code !== 'string' || typeof data.abholen !== 'string')
      throw new AblagoError('no_ablago', `HTTP ${status}`);
    const until = Date.parse(data.gueltigBis);
    return {
      code: data.code,
      secret: data.abholen,
      until: Number.isFinite(until) ? until : Date.now() + 10 * 60_000,
      interval: Math.min(Math.max(Number(data.intervall) || 3, 1), 60),
    };
  }

  /** Has the person decided? `waiting`, `declined`, `expired` or – exactly once – the key. */
  async collectKey(secret) {
    const { status, data } = await this.#request('POST', '/geraete/koppeln/abholen', { json: { abholen: secret } });
    if (status === 202) return { state: 'waiting' };
    if (status === 403 && data?.stand === 'abgelehnt') return { state: 'declined' };
    if (status === 410) return { state: 'expired' };
    if (status === 200 && typeof data?.schluessel === 'string') return { state: 'allowed', key: data.schluessel };
    throw new AblagoError('unavailable', `HTTP ${status}`);
  }

  /** Deliver one email. @param {Blob} raw @returns {Promise<string>} id of the post */
  async sendMail(raw, name) {
    const { status, data } = await this.#request('POST', `/post/maildatei?name=${encodeURIComponent(name)}`, {
      body: raw,
      timeout: UPLOAD_MS,
    });
    if (status === 201 && typeof data?.id === 'string') return data.id;
    const code = { 401: 'disconnected', 403: 'forbidden', 404: 'no_ablago', 413: 'too_large', 422: 'unreadable', 429: 'limit' }[status];
    throw new AblagoError(code ?? (status >= 500 ? 'unavailable' : 'unexpected'), `HTTP ${status}`);
  }

  /** Where a delivered email is: still in New post, and the link to it. */
  async mailState(id) {
    const { status, data } = await this.#request('GET', `/post/maildatei/${encodeURIComponent(id)}`);
    if (status !== 200 || !data) throw new AblagoError('unexpected', `HTTP ${status}`);
    return { isNew: data.neu === true, link: linkTo(this.address, data.link) };
  }
}

/** Small helpers for the pages. Texts always go in as text, never as HTML. */

/** @param {string} key @param {...(string|number)} values */
export const t = (key, ...values) => browser.i18n.getMessage(key, values.map(String)) || key;

export const $ = (id) => document.getElementById(id);

/** Fill in every `data-i18n` of the page. */
export function translate() {
  document.documentElement.lang = browser.i18n.getUILanguage().startsWith('de') ? 'de' : 'en';
  for (const el of document.querySelectorAll('[data-i18n]')) el.textContent = t(el.dataset.i18n);
}

/** Show exactly one of the sections. */
export function show(id) {
  for (const s of document.querySelectorAll('main > section')) s.hidden = s.id !== id;
}

export const openLink = (link) => browser.windows.openDefaultBrowser(link);

'use strict';

const { ausloeser, vollstaendig } = require('./auswertung');

/** Höchstens eine Runde je 10 Sekunden, wie oft Ablago auch anstößt. */
const MINDESTABSTAND_MS = 10000;

/**
 * Regelmäßige Abfrage der Zahlen mit If-None-Match. Reine Logik: Zeitgeber und Rückmeldungen kommen von außen
 * (im Gerät von Homey, in den Tests von `node:test`).
 *
 * Ablauf je Runde: Abruf mit dem ETag der letzten Antwort → bei 304 nichts weiter, bei 200 neue Werte melden und
 * Auslöser für jeden Anstieg. Fehler werden gemeldet; die nächste Runde kommt trotzdem nach dem Abstand.
 * Nennt Ablago im Wartungsmodus eine Wartezeit (`Retry-After`), kommt die nächste Runde nach dieser Zeit,
 * höchstens aber nach dem eingestellten Abstand.
 *
 * Ein **Anstoß** (Ablago ruft per Automatisierung „URL aufrufen“ die App auf) holt die nächste Runde vor. Er bringt
 * keine Daten mit; die Zahlen kommen wie immer aus dem Abruf. Anstöße kurz nacheinander fasst die Abfrage zusammen:
 * höchstens eine Runde je Mindestabstand, und kam ein Anstoß während einer laufenden Runde, folgt genau eine weitere.
 */
class Zaehlerabfrage {
  /**
   * @param {{
   *   verbindung: { zaehler(etag?: string): Promise<any> },
   *   abstandMs: number,
   *   vorher?: import('./auswertung').Zahlen | null,
   *   werte?: (zahlen: import('./auswertung').Zahlen) => unknown,
   *   ausloeser?: (a: import('./auswertung').Ausloeser) => unknown,
   *   ok?: () => unknown,
   *   fehler?: (e: Error) => unknown,
   *   setTimeout?: (f: () => void, ms: number) => unknown,
   *   clearTimeout?: (t: any) => void,
   *   mindestabstandMs?: number,
   *   jetzt?: () => number,
   * }} o
   */
  constructor(o) {
    this.o = o;
    this.etag = '';
    this.vorher = vollstaendig(o.vorher) || null;
    this.zeitgeber = null;
    this.faelligUm = 0;
    this.laeuft = false;
    this.aktiv = false;
    this.nachlauf = false;
    this.letzteRunde = -Infinity;
    this.mindestabstandMs = o.mindestabstandMs ?? MINDESTABSTAND_MS;
    this.jetzt = o.jetzt || Date.now;
    this.setTimeout = o.setTimeout || setTimeout;
    this.clearTimeout = o.clearTimeout || clearTimeout;
  }

  /** Startet sofort mit einem Abruf und danach im Abstand. */
  start() {
    this.aktiv = true;
    return this.runde();
  }

  stop() {
    this.aktiv = false;
    if (this.zeitgeber) this.clearTimeout(this.zeitgeber);
    this.zeitgeber = null;
    this.nachlauf = false;
  }

  /** @param {number} [ms] Wartezeit bis zur nächsten Runde, sonst der eingestellte Abstand */
  planen(ms = this.o.abstandMs) {
    if (!this.aktiv) return;
    if (this.zeitgeber) this.clearTimeout(this.zeitgeber);
    this.faelligUm = this.jetzt() + ms;
    this.zeitgeber = this.setTimeout(() => { this.zeitgeber = null; this.runde(); }, ms);
  }

  /**
   * Anstoß von außen: die nächste Runde vorziehen – sofort, wenn die letzte mindestens den Mindestabstand her ist,
   * sonst zum frühesten erlaubten Zeitpunkt. Ist die nächste Runde ohnehin früher geplant, bleibt sie.
   * @returns {boolean} false, wenn die Abfrage nicht läuft (Gerät gestoppt oder Fehler bei der Stufe)
   */
  anstossen() {
    if (!this.aktiv) return false;
    if (this.laeuft) {
      this.nachlauf = true;
      return true;
    }
    const warten = Math.max(0, this.letzteRunde + this.mindestabstandMs - this.jetzt());
    if (this.zeitgeber && this.faelligUm <= this.jetzt() + warten) return true;
    this.planen(warten);
    return true;
  }

  /** Ein Abruf. Läuft schon einer, passiert nichts (keine Überholer bei langsamen Antworten). */
  async runde() {
    if (this.laeuft) return;
    this.laeuft = true;
    this.nachlauf = false;
    this.letzteRunde = this.jetzt();
    let warten = this.o.abstandMs;
    try {
      const r = await this.o.verbindung.zaehler(this.etag || undefined);
      this.etag = r.etag || this.etag;
      if (r.geaendert) {
        const liste = ausloeser(this.vorher, r.zahlen);
        this.vorher = r.zahlen;
        await this.o.werte?.(r.zahlen);
        for (const a of liste) await this.o.ausloeser?.(a);
      }
      await this.o.ok?.();
    } catch (e) {
      const sek = e && /** @type {{ wiederholenNach?: number }} */ (e).wiederholenNach;
      if (sek && sek > 0) warten = Math.min(this.o.abstandMs, sek * 1000);
      await this.o.fehler?.(/** @type {Error} */ (e));
    } finally {
      this.laeuft = false;
      // Kam während der Runde ein Anstoß, war die Antwort vielleicht schon zu alt: noch einmal nach dem Mindestabstand.
      if (this.nachlauf) warten = Math.min(warten, this.mindestabstandMs);
      this.nachlauf = false;
      this.planen(warten);
    }
  }
}

module.exports = { Zaehlerabfrage, MINDESTABSTAND_MS };

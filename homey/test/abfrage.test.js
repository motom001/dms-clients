'use strict';

const assert = require('node:assert/strict');
const { after, before, describe, it } = require('node:test');
const { DmsVerbindung } = require('../lib/dms');
const { Zaehlerabfrage } = require('../lib/abfrage');
const { starteFakeDms } = require('./fake-dms');

/** Zeitgeber, den der Test von Hand weiterschaltet: eine Runde = ein Abfrage-Abstand. */
function handuhr() {
  let naechste = null;
  return {
    setTimeout: (f, ms) => { naechste = { f, ms }; return naechste; },
    clearTimeout: (t) => { if (naechste === t) naechste = null; },
    get abstand() { return naechste && naechste.ms; },
    async weiter(abfrage) { const n = naechste; naechste = null; assert.ok(n, 'nächste Runde geplant'); n.f(); while (abfrage.laeuft) await new Promise((r) => setImmediate(r)); },
  };
}

describe('Regelmäßige Abfrage', () => {
  let dms;
  before(async () => { dms = await starteFakeDms(); });
  after(async () => { await dms.stopp(); });

  it('meldet Werte, löst nach neuer Post innerhalb eines Abstands aus und fragt sonst mit If-None-Match', async () => {
    dms.setze({ neuePost: 0, zuErledigen: 1, ueberfaellig: 0 });
    const uhr = handuhr();
    const werte = [];
    const ausgeloest = [];
    let fehler = 0;
    const a = new Zaehlerabfrage({
      verbindung: new DmsVerbindung({ adresse: dms.adresse, schluessel: 'dms_zaehlerLenaTestschluessel' }),
      abstandMs: 5 * 60000,
      werte: (z) => werte.push({ ...z }),
      ausloeser: (x) => ausgeloest.push(x),
      fehler: () => { fehler += 1; },
      setTimeout: uhr.setTimeout,
      clearTimeout: uhr.clearTimeout,
    });
    await a.start();
    assert.equal(werte.length, 1);
    assert.equal(werte[0].zuErledigen, 1);
    assert.equal(ausgeloest.length, 0, 'erster Abruf löst nichts aus');
    assert.equal(uhr.abstand, 300000);

    await uhr.weiter(a);
    assert.equal(dms.zustand.antworten.at(-1).status, 304);
    assert.equal(werte.length, 1, 'bei 304 keine neuen Werte');

    dms.setze({ neuePost: 1, zuErledigen: 0 }); // Aufgabe erledigt: löst nichts aus
    await uhr.weiter(a);
    assert.equal(werte.length, 2);
    assert.deepEqual(ausgeloest, [{ karte: 'neue_post', tokens: { neue_post: 1, dazu: 1 } }]);

    await uhr.weiter(a);
    assert.equal(ausgeloest.length, 1, 'kein zweites Mal für dieselbe Post');
    assert.equal(fehler, 0);
    a.stop();
    assert.equal(uhr.abstand, null);
  });

  it('löst nach einem Neustart für Post aus, die in der Zwischenzeit kam (Vorwerte vom Gerät)', async () => {
    dms.setze({ neuePost: 4, zuErledigen: 1, ueberfaellig: 0 });
    const uhr = handuhr();
    const ausgeloest = [];
    const a = new Zaehlerabfrage({
      verbindung: new DmsVerbindung({ adresse: dms.adresse, schluessel: 'dms_lesenLenaTestschluessel00' }),
      abstandMs: 60000,
      vorher: { neuePost: 3, zuErledigen: 0, ueberfaellig: 0 },
      ausloeser: (x) => ausgeloest.push(x),
      setTimeout: uhr.setTimeout,
      clearTimeout: uhr.clearTimeout,
    });
    await a.start();
    a.stop();
    assert.deepEqual(ausgeloest.map((x) => x.karte), ['neue_post', 'neue_aufgabe']);
  });

  it('meldet Fehler und versucht es im nächsten Abstand wieder', async () => {
    const uhr = handuhr();
    const fehler = [];
    let ok = 0;
    const a = new Zaehlerabfrage({
      verbindung: new DmsVerbindung({ adresse: dms.adresse, schluessel: 'dms_zaehlerLenaTestschluessel' }),
      abstandMs: 60000,
      ok: () => { ok += 1; },
      fehler: (e) => fehler.push(e.code),
      setTimeout: uhr.setTimeout,
      clearTimeout: uhr.clearTimeout,
    });
    dms.zustand.wartung = true;
    await a.start();
    assert.deepEqual(fehler, ['wartung']);
    dms.zustand.wartung = false;
    await uhr.weiter(a);
    assert.equal(ok, 1, 'wieder in Ordnung');
    a.stop();
  });

  it('wartet im Wartungsmodus nur so lange, wie Ablago sagt (Retry-After), höchstens einen Abstand', async () => {
    const uhr = handuhr();
    const fehler = [];
    const a = new Zaehlerabfrage({
      verbindung: new DmsVerbindung({ adresse: dms.adresse, schluessel: 'dms_zaehlerLenaTestschluessel' }),
      abstandMs: 5 * 60000,
      fehler: (e) => fehler.push(e.code),
      setTimeout: uhr.setTimeout,
      clearTimeout: uhr.clearTimeout,
    });
    dms.zustand.wartung = true;
    try {
      await a.start();
      assert.deepEqual(fehler, ['wartung']);
      assert.equal(uhr.abstand, 120000, 'nach Retry-After (120 s) statt nach 5 Minuten');
      await uhr.weiter(a);
      assert.equal(uhr.abstand, 120000);
    } finally {
      dms.zustand.wartung = false;
    }
    await uhr.weiter(a);
    assert.equal(uhr.abstand, 300000, 'danach wieder der eingestellte Abstand');
    a.stop();
  });

  it('Anstoß von Ablago: fragt sofort, fasst Anstöße kurz nacheinander zusammen, höchstens alle 10 Sekunden', async () => {
    dms.setze({ neuePost: 0, zuErledigen: 0, ueberfaellig: 0 });
    const uhr = handuhr();
    let jetzt = 1_000_000;
    const ausgeloest = [];
    const a = new Zaehlerabfrage({
      verbindung: new DmsVerbindung({ adresse: dms.adresse, schluessel: 'dms_zaehlerLenaTestschluessel' }),
      abstandMs: 5 * 60000,
      ausloeser: (x) => ausgeloest.push(x.karte),
      setTimeout: uhr.setTimeout,
      clearTimeout: uhr.clearTimeout,
      jetzt: () => jetzt,
    });
    assert.equal(a.anstossen(), false, 'vor dem Start nichts');
    await a.start();
    const abrufe = () => dms.zustand.antworten.filter((r) => r.pfad === '/api/v1/ich/zaehler').length;
    const vorher = abrufe();

    // Kurz nach der letzten Runde: nicht sofort, sondern nach dem Rest der 10 Sekunden.
    jetzt += 4000;
    dms.setze({ neuePost: 1 });
    assert.equal(a.anstossen(), true);
    assert.equal(uhr.abstand, 6000);
    assert.equal(a.anstossen(), true);
    assert.equal(uhr.abstand, 6000, 'zweiter Anstoß zieht nichts weiter vor');
    jetzt += 6000;
    await uhr.weiter(a);
    assert.equal(abrufe(), vorher + 1, 'zwei Anstöße, eine Runde');
    assert.deepEqual(ausgeloest, ['neue_post']);
    assert.equal(uhr.abstand, 300000, 'danach wieder der eingestellte Abstand');

    // Lange nach der letzten Runde: sofort.
    jetzt += 60000;
    a.anstossen();
    assert.equal(uhr.abstand, 0);
    await uhr.weiter(a);
    assert.equal(abrufe(), vorher + 2);
    assert.equal(dms.zustand.antworten.at(-1).status, 304, 'auch beim Anstoß mit If-None-Match');

    // Anstoß während einer laufenden Runde: genau eine weitere Runde nach dem Mindestabstand.
    jetzt += 60000;
    const runde = a.runde();
    a.anstossen();
    a.anstossen();
    await runde;
    assert.equal(uhr.abstand, 10000);
    a.stop();
    assert.equal(a.anstossen(), false, 'nach dem Stopp nichts');
  });

  it('wartet nie länger als den eingestellten Abstand, auch wenn Retry-After länger ist', async () => {
    const uhr = handuhr();
    const a = new Zaehlerabfrage({
      verbindung: new DmsVerbindung({ adresse: dms.adresse, schluessel: 'dms_zaehlerLenaTestschluessel' }),
      abstandMs: 60000,
      setTimeout: uhr.setTimeout,
      clearTimeout: uhr.clearTimeout,
    });
    dms.zustand.wartung = true;
    try {
      await a.start();
      assert.equal(uhr.abstand, 60000);
    } finally {
      dms.zustand.wartung = false;
      a.stop();
    }
  });
});

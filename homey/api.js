'use strict';

/**
 * Anstoß von Ablago: Eine Automatisierung mit der Dann-Karte „URL aufrufen“ ruft
 * auf dem Homey Pro den Pfad `/api/app/app.ablago.clients.homey/anstoss` auf (POST oder GET), und die App fragt
 * sofort ab, statt bis zum nächsten Abfrage-Abstand zu warten.
 *
 * Die Adresse ist ohne Anmeldung erreichbar („public“), denn Ablago meldet sich bei anderen Systemen nicht an.
 * Darum liest die App vom Aufruf nichts: weder Inhalt noch Parameter noch Signatur. Er zieht nur die nächste Abfrage
 * vor; wer ihn im Heimnetz nachmacht, erreicht damit höchstens, dass Homey öfter nachfragt – nie öfter als alle
 * 10 Sekunden je Gerät (lib/abfrage.js). Die Antwort ist immer gleich und verrät nichts über die Geräte.
 */
module.exports = {
  async anstoss({ homey }) {
    homey.app.anstossen();
    return { ergebnis: 'angenommen' };
  },
};

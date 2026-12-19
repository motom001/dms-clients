'use strict';

const Homey = require('homey');

/**
 * Ablago für Homey Pro: neue Post, Zu erledigen und Überfälliges aus der selbst gehosteten Dokumentenablage.
 * Die App spricht nur mit der Adresse von Ablago, die du beim Gerät einträgst – keine Telemetrie, keine Dritten.
 */
module.exports = class DmsApp extends Homey.App {
  async onInit() {
    this.log('Ablago-App gestartet');
  }

  /**
   * Anstoß von außen (api.js): Alle Geräte „Ablago“ fragen gleich ab. Der Anstoß bringt keine Daten mit und
   * verrät nichts; die Zahlen kommen wie immer mit dem Schlüssel des Geräts aus Ablago.
   */
  anstossen() {
    const geraete = this.homey.drivers.getDriver('dms').getDevices();
    for (const g of geraete) g.anstossen();
  }
};

"""Einfache Datenklassen für die Antworten der Handschicht.

Unbekannte Felder in Antworten werden übergangen: Ablago darf neue Felder hinzufügen, ohne dass ältere Fassungen
dieses Clients scheitern (Grundsatz für alle Clients, siehe CONTRIBUTING.md).
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from typing import Any


def _ganzzahl(daten: dict[str, Any], schluessel: str) -> int:
    wert: Any = daten.get(schluessel, 0)
    # bool ist in Python eine Unterklasse von int – das wäre hier eine kaputte Antwort.
    if isinstance(wert, bool) or not isinstance(wert, int) or wert < 0:
        raise ValueError(f"Feld {schluessel!r} ist keine Zahl ab 0: {wert!r}")
    return int(wert)


def _zeitpunkt(text: Any) -> datetime | None:
    if not isinstance(text, str) or not text:
        return None
    try:
        # Ablago schickt UTC mit „Z“; so liest es auch jede Python-Version sicher als UTC.
        return datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return None


@dataclass(frozen=True, slots=True)
class Zaehlerstand:
    """Zahlen einer Person, wie sie `GET /api/v1/ich/zaehler` liefert."""

    #: Post im Stand „Neu“ für diese Person oder ohne Empfänger.
    neue_post: int
    #: Mappen unter „Zu erledigen“.
    zu_erledigen: int
    #: Offene Fristen, Erinnerungen und Aufgaben mit Datum vor heute.
    ueberfaellig: int
    #: Zählt hoch, sobald sich eine Zahl ändert.
    stand: int
    #: Wann sich die Zahlen zuletzt geändert haben.
    geaendert: datetime | None

    @classmethod
    def from_api(cls, daten: dict[str, Any]) -> Zaehlerstand:
        return cls(
            neue_post=_ganzzahl(daten, "neuePost"),
            zu_erledigen=_ganzzahl(daten, "zuErledigen"),
            ueberfaellig=_ganzzahl(daten, "ueberfaellig"),
            stand=_ganzzahl(daten, "stand"),
            geaendert=_zeitpunkt(daten.get("geaendert")),
        )


@dataclass(frozen=True, slots=True)
class Gesundheit:
    """Zustand von Ablago, wie ihn `GET /api/gesundheit` liefert – ohne Anmeldung, ohne Version."""

    #: True, wenn Ablago läuft und die Datenbank antwortet.
    ok: bool
    #: „laeuft“ oder der Grund, z. B. „datenbank“.
    zustand: str
    #: Seit wann der Zustand besteht, wenn Ablago es meldet.
    seit: datetime | None

    @classmethod
    def from_api(cls, daten: dict[str, Any]) -> Gesundheit:
        return cls(
            ok=daten.get("ok") is True,
            zustand=str(daten.get("zustand") or ("laeuft" if daten.get("ok") is True else "unbekannt")),
            seit=_zeitpunkt(daten.get("seit")),
        )


def _text(daten: dict[str, Any], schluessel: str) -> str:
    wert: Any = daten.get(schluessel)
    if not isinstance(wert, str):
        raise ValueError(f"Feld {schluessel!r} ist kein Text: {wert!r}")
    return wert


@dataclass(frozen=True, slots=True)
class Paketstand:
    """Ein installiertes Paket im Betriebszustand."""

    id: str
    name: str
    #: Installierte Version.
    version: str
    #: Katalog, aus dem das Paket stammt – dort steht die neueste Version; None bei hochgeladenen Paketen.
    katalog: str | None

    @classmethod
    def from_api(cls, daten: dict[str, Any]) -> Paketstand:
        katalog = daten.get("katalog")
        return cls(
            id=_text(daten, "id"),
            name=str(daten.get("name") or daten.get("id")),
            version=_text(daten, "version"),
            katalog=katalog if isinstance(katalog, str) and katalog else None,
        )


@dataclass(frozen=True, slots=True)
class Sicherungsstand:
    """Zustand der Sicherung im Betriebszustand."""

    #: „ok“, „zu-alt“, „fehlgeschlagen“ oder „keine“ (neuere Ablago-Fassungen dürfen weitere Werte schicken).
    zustand: str
    #: Ende der letzten erfolgreichen Sicherung.
    letzte_erfolgreiche: datetime | None

    @classmethod
    def from_api(cls, daten: dict[str, Any]) -> Sicherungsstand:
        return cls(zustand=_text(daten, "zustand"), letzte_erfolgreiche=_zeitpunkt(daten.get("letzteErfolgreiche")))


@dataclass(frozen=True, slots=True)
class Warnung:
    """Eine Meldungsart der Werkbank-Übersicht: fester Code, Stufe und wie oft sie gerade ansteht."""

    #: Fester Code ohne Ids und Namen, z. B. „sicherung.fehler“ oder „mail“.
    code: str
    #: „kritisch“ (rot), „warnung“ (gelb) oder „hinweis“.
    stufe: str
    anzahl: int

    @classmethod
    def from_api(cls, daten: dict[str, Any]) -> Warnung:
        return cls(code=_text(daten, "code"), stufe=_text(daten, "stufe"), anzahl=_ganzzahl(daten, "anzahl"))


@dataclass(frozen=True, slots=True)
class Betriebszustand:
    """Wie es um eine Ablago steht, wie es `GET /api/v1/betrieb/zustand` liefert – nur Codes und Zahlen.

    Braucht einen Schlüssel der Stufe „Betriebszustand“ (motom001/dms#1822). ``pakete`` und ``sicherung`` sind None,
    wenn die Person diese Bereiche nicht verwaltet.
    """

    #: Installierte Version von Ablago.
    version: str
    pakete: tuple[Paketstand, ...] | None
    sicherung: Sicherungsstand | None
    #: Offene Meldungen der Werkbank-Übersicht je Stufe (bewusst akzeptierte zählen nicht).
    kritisch: int
    warnungen: int
    hinweise: int
    codes: tuple[Warnung, ...]

    @classmethod
    def from_api(cls, daten: dict[str, Any]) -> Betriebszustand:
        ablago = daten.get("ablago")
        if not isinstance(ablago, dict):
            raise ValueError("Feld 'ablago' fehlt")
        pakete = daten.get("pakete")
        sicherung = daten.get("sicherung")
        warnungen = daten.get("warnungen")
        if not isinstance(warnungen, dict):
            raise ValueError("Feld 'warnungen' fehlt")
        codes = warnungen.get("codes") or []
        return cls(
            version=_text(ablago, "version"),
            pakete=tuple(Paketstand.from_api(p) for p in pakete if isinstance(p, dict))
            if isinstance(pakete, list)
            else None,
            sicherung=Sicherungsstand.from_api(sicherung) if isinstance(sicherung, dict) else None,
            kritisch=_ganzzahl(warnungen, "kritisch"),
            warnungen=_ganzzahl(warnungen, "warnung"),
            hinweise=_ganzzahl(warnungen, "hinweis"),
            codes=tuple(Warnung.from_api(c) for c in codes if isinstance(c, dict)) if isinstance(codes, list) else (),
        )

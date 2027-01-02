# OnlySwitch Local

[简体中文](README.md) · [English](README.en.md) · **Deutsch**

OnlySwitch Local ist ein macOS-Menüleistenprogramm auf Grundlage von [OnlySwitch](https://github.com/jacklandrin/OnlySwitch). Es vereint Schalter, Radio, Audiosteuerung und Systemwerkzeuge in einer anpassbaren Oberfläche. Die Local-Ausgabe verwendet eine eigene App-Identität und eigene Daten und ergänzt ausgewählte Funktionen des Originalprojekts um separat gepflegte Änderungen.

[Local herunterladen](https://github.com/hoogrey/OnlySwitch/releases/latest) · [Versionsverlauf](https://github.com/hoogrey/OnlySwitch/releases) · [Lokale Build-Anleitung](doc/local-build.md)

## Local im Überblick

### Neu in 3.19.0

- Der **Systemmonitor** zeigt in zwei Spalten die Auslastung einzelner CPU-Kerne, verfügbare GPU-Statistiken und die Prozesse mit dem größten Speicherbedarf. Netzwerkdetails, Batteriezustand und die letzten 60 Leistungsmesswerte lassen sich aufklappen. Ein Klick auf die gemeinsame Menüleistenanzeige öffnet den Monitor. Ist der Tab ausgeblendet, öffnet oder schließt der Klick nur das Fenster. Nach dem Schließen endet die Messung für das jeweilige Fenster. Sichtbare Statusmodule werden weiter aktualisiert.
- Den **Symbolabstand** kannst du im neuen Tab, in den Einstellungen zum Ausblenden der Menüleistensymbole oder in Only Control auf 0 bis 24 Punkte einstellen (Standard 16). Für die Suche nach Apps mit Menüleistensymbolen ist der Zugriff auf die Bedienungshilfen erforderlich. Der Regler funktioniert auch ohne diese Berechtigung. OnlySwitch startet ausgewählte Apps erst nach Bestätigung neu. Der eigene Neustart erfordert eine separate Bestätigung. Systemsymbole übernehmen den Abstand bei der nächsten Anmeldung.
- Die **zweite Zeile** bleibt nach dem Klick geöffnet und zeigt unterstützte Menüs unter dem jeweiligen Symbol. Unter macOS 27 bleiben Symbole nach Ruhezustand und Bildschirmsperre ausgeblendet. Wenn OnlySwitch beim Ausblenden der Notch den Menüleistenhintergrund ausschaltet, stellt es ihn beim Entfernen des Streifens oder beim Beenden wieder her.

Das Desktop-Haustier fragt Wiedergabedaten und Sitzungsprotokolle seltener ab. Die Dock-Schallwelle läuft mit 20 Bildern pro Sekunde. Die Version behebt außerdem die fehlerhafte Erkennung des Stromsparmodus auf einigen Macs, einen Absturz beim Abbrechen einer Passwortabfrage und ein Problem beim Beenden nach dem Herunterladen eines Updates.

![Systemmonitor in 3.19.0 mit Beispieldaten zu CPU, GPU, Arbeitsspeicher, Festplatte, Batterie und Netzwerk](doc/images/local/de/monitor.png)

### Neu in 3.18.0

- **Codex-Nutzung** und die Karten in Only Control zeigen bei Pro zuerst das Wochenlimit, bei Plus und Standard Business das Fünfstundenlimit und bei verbrauchsabhängiger Abrechnung das Guthaben. Es erscheinen nur gemeldete Limits. Bei Abos stehen Guthaben und Limit-Zurücksetzungen unter „Zusätzliche Nutzung“, auch wenn der gemeldete Wert null ist.
- **Modellanbieter** erlaubt die direkte Auswahl des gemeinsamen Modells für Only Agent, Skywalk und Evolution. API-Schlüssel werden beim Bearbeiten im Schlüsselbund gespeichert. Die Prüfung unterscheidet abgelehnte Schlüssel, erschöpfte Kontingente und Verbindungsfehler. Prüfe bei OpenAI-kompatiblen Diensten, ob Adresse und Schlüssel zum selben Dienst gehören.
- **Fortlaufendes Gespräch** ist in Skywalk standardmäßig aus. Wähle Codex oder Ollama und aktiviere die Funktion in den Einstellungen. Tippe den Sprechkurzbefehl zum Starten und erneut zum Beenden an. Bei geringem Echo, etwa mit Kopfhörern, kannst du die Sprachausgabe unterbrechen. Auch Personen in der Nähe können zu hören sein. Bestätige Schritte per Klick oder halte beim Sprechen den Kurzbefehl gedrückt.
- **Skywalk** kann Codeeditoren und Programmierassistenten bedienen und Webseiten scrollen. Bei installiertem [Orca](https://github.com/stablyai/orca) lässt sich „Aufgaben an Orca geben“ separat einschalten. Prüfe die zitierten Bildschirminhalte im Entwurf. Erst ein Klick auf „Erstellen“ sendet die Aufgabe an den Anbieter des gewählten Programmierassistenten.
- **Fenster** lassen sich mit Only Control auch über anderen Apps im Vollbild bedienen. Beim automatischen Öffnen nach einem Bildschirmfoto behält die aktive App den Tastaturfokus. „Fenster ausblenden“ stellt die vorherige Reihenfolge der Apps wieder her.

![Codex-Nutzung: Beispiel für Pro-Wochenlimit und zusätzliche Nutzung](doc/images/local/de/codex-usage.png)

*Beispieldaten: Pro-Wochenlimit und zusätzliche Nutzung mit dem Wert null.*

### Anpassbare Steuerung

Auf der Steuerungsseite lassen sich Schalter, Kurzbefehle, Lautstärke, Helligkeit, Medien und Systemstatus kombinieren. Local ergänzt den ursprünglichen Editor um Verbesserungen bei unterschiedlich großen Kacheln, CPU/GPU und mehreren Laufwerken sowie beim Aufrufen des Fensters über Spaces hinweg und bei Klicks auf das Menüleistensymbol.

Ab 3.10.0 öffnet ein Klick auf den Layoutnamen oben rechts das Menü zum Wechseln, Erstellen, Duplizieren, Umbenennen und Löschen von Layouts. Du kannst beispielsweise dein Alltagslayout duplizieren und der Kopie CPU- und Speicherkacheln für die Entwicklung hinzufügen. Jedes Layout speichert Reihenfolge, Größe und Sichtbarkeit der Kacheln separat. Die letzte Auswahl bleibt nach einem Neustart erhalten. Das letzte Layout lässt sich nicht löschen.

Beim Upgrade wird das bisherige Layout zum Standardlayout. „Layout exportieren“ speichert das aktuelle Layout als JSON-Datei. „Layout importieren“ fügt ein eigenes Layout hinzu und nummeriert gleichnamige Layouts. Vorübergehend nicht verfügbare Module erscheinen wieder, sobald sie verfügbar sind. Die Einstellungssicherung enthält alle Layouts und die aktuelle Auswahl. Prüfe vor dem Teilen die Namen des Layouts und der Kurzbefehle sowie die App-Kennungen.

![Anpassbares Kontrollpanel von OnlySwitch Local](doc/images/local/controls.png)

*Aufnahme aus Local 3.10.0 mit chinesischer Oberfläche. Die Tailscale-Adresse ist unkenntlich gemacht.*

### Radio und Audio

Im Radio-Tab der Menüleistenliste oder von Only Control lassen sich favorisierte Sender abspielen und wechseln sowie die Lautstärke einstellen. Nach einer Unterbrechung oder dem Ende der Wiedergabe versucht die App automatisch eine erneute Verbindung. Ein optionaler Leuchteffekt am unteren Rand folgt dem tatsächlichen Audiospektrum. Local koordiniert die Wiedergabesitzungen von Radio und Apple Music; Radio und Hintergrundgeräusche lassen sich unabhängig voneinander aktivieren. Radio benötigt eine Netzwerkverbindung.

Unter Einstellungen → Radio kannst du für jeden Favoriten bis zu 32 Ersatz-URLs eintragen, eine pro Zeile. Scheitert der erneute Verbindungsaufbau, probiert der Player die Adressen in dieser Reihenfolge aus. Ist der Mac offline, wartet er auf das Netzwerk. Bisherige Favoriten und Sicherungen mit nur einer URL bleiben nutzbar.

Öffne neben einem Favoriten **Verbindungen** und wähle **Verbindungen testen**. Die Messung beginnt beim Senden der Anfrage und endet, sobald macOS der App das erste Byte des Antwortinhalts liefert. Fehlt die Angabe zum Inhaltstyp, kann macOS zur Erkennung des Formats zunächst Daten puffern. Ein kleinerer Wert bedeutet eine schnellere Antwort bei diesem Versuch. Er gibt keinen Aufschluss über die Audiobitrate oder die dauerhafte Wiedergabequalität.

Der Test überspringt URLs mit eingebettetem Benutzernamen oder Passwort und lässt Favoriten unverändert. Du kannst ihn jederzeit abbrechen und für den aktuellen Sender die Verbindung wechseln. Der Abschalttimer läuft weiter. Die letzten 30 manuellen und automatischen Wechsel bleiben für die laufende Sitzung im Speicher. Der Verlauf enthält keine Stream-Adressen.

![Verbindungen testen und auswählen sowie die letzten Wechsel ansehen](doc/images/local/de/routes.png)

*Die neuen Bildschirmfotos zeigen die auf einem Mac ausgeführte Version 3.16.0 mit Beispieldaten für Sender, Geräte, Datenträger, Berechtigungen und Messwerte.*

Während der Wiedergabe zeigt das Bedienfeld den aktiven Stream, den Verbindungsstatus, die gemessene mittlere Audiobitrate und das Audioformat an. Fehlende Werte erscheinen als „Nicht verfügbar“. Der Abschalttimer bietet 1, 5, 15, 30, 45, 60 oder 90 Minuten. Er zeigt die Restzeit an und lässt sich abbrechen. Beim Senderwechsel und beim Schließen des Bedienfelds läuft er weiter. Nach Ablauf stoppt nur das Radio. Apple Music und Hintergrundgeräusche bleiben unberührt.

![Radioseite von OnlySwitch Local, chinesische Oberfläche](doc/images/local/radio.png)

*Radio vor dem Start in Local 3.9.0. Während der Wiedergabe zeigt 3.9.3 zusätzlich den aktiven Stream, die Audiodaten und das Menü für den Abschalttimer.*

Ab 3.14.0 gilt **Einstellungen → Allgemein → Schallwelleneffekt** für Radio, Apple Music und Spotify. Die bisherige Einstellung bleibt erhalten. Während der Wiedergabe hat das Radio Vorrang. Für das tatsächliche Spektrum externer Player sind macOS 14.4 oder neuer und Zugriff auf das Systemaudio erforderlich. Ohne Audiosignal erscheinen simulierte Wellen. Ab macOS 26 leuchtet bei erteiltem Zugriff auf die Bedienungshilfen auch das Dock. „Transparenz reduzieren“ blendet diesen Effekt aus.

Version 3.14.1 behebt einen Absturz beim Laden von Albumcovern aus Apple Music in Only Control. Fehlt das Cover oder lässt es sich nicht lesen, zeigt die Karte eine Musiknote an. Titelinformationen und Wiedergabesteuerung bleiben verfügbar.

### Skywalk-Bildschirmassistent

Version 3.15.0 erweitert Screen Guide zu Skywalk. Aktiviere unter macOS 26 oder neuer **Einstellungen → Skywalk**, wähle ein Modell mit Bildunterstützung und lege einen Kurzbefehl fest. Drücke ihn oder wähle **Zum Bildschirm fragen** im Menü des Desktop-Haustiers, um eine Frage einzugeben. Halte standardmäßig Control-S für Spracheingaben gedrückt. Rückfragen, vorgelesene Antworten und schrittweise Anleitungen mit hervorgehobenen Bedienelementen werden unterstützt.

Aktiviere **Apps auf Anfrage bedienen** und erlaube Bedienungshilfen, damit Skywalk in Apps klicken, tippen, scrollen, Menüs wählen und zeichnen sowie Apps öffnen, wechseln und beenden kann. Ergänze Anweisungen während eines Ablaufs oder setze die letzte Aufgabe fort. Standardmäßig erfordert jeder Schritt außer Scrollen eine Bestätigung. Gewöhnliche Schritte können automatisch laufen; erkannte riskante Schritte und Browseraktionen fragen weiterhin nach. Änderungen an OnlySwitch-Schaltern erfordern immer eine Bestätigung. Skywalk stoppt bei erkannten Passwörtern, Zahlungen und Berechtigungsanfragen. Abschließende Aktionen wie das Leeren des Papierkorbs bleiben dir überlassen. Esc stoppt den Ablauf. Modelle können Fehler machen; beobachte daher die Ausführung.

Mit „Merke dir …“ und deiner Bestätigung lässt sich eine Präferenz speichern. In den Einstellungen kannst du sie ansehen und löschen. Local speichert Erinnerungen getrennt als Klartext unter `~/.onlyswitch-local/memories`. Einzelne Erinnerungen lassen sich auf Modelle auf diesem Mac beschränken. Speichere dort keine Passwörter.

Skywalk ist anfangs deaktiviert. Bildschirmfotos benötigen die Bildschirmaufnahmeberechtigung, Spracheingaben Mikrofonzugriff. Spracherkennung erfolgt auf diesem Mac; Aufnahmen werden weder gespeichert noch an das Modell gesendet. Bestätige Anbieter und Host vor dem ersten Senden. Fragen, Gespräch, Bildschirmfotos und passende Erinnerungen gehen an das gewählte Modell. Bei App-Aktionen werden auch sichtbarer Text, Fenstertitel und Steuerelementinhalte übertragen; Passwortfelder und Browsermenübefehle sind ausgenommen. Local speichert keine Bildschirmfotos. Aktivierung und Zustimmung zum Übertragungsziel sind von Sicherungen ausgeschlossen.

### Einstellungssuche und Batteriestatus

Drücke in den Einstellungen ⌘F, gib einen Suchbegriff ein und wähle einen Treffer. Mit der Eingabetaste öffnest du den ersten Treffer. Ab 3.16.0 findest du so unter anderem „Updates automatisch laden“, „Letzte Updateprüfung“, „Release-Seite öffnen“, Ersatz-URLs, Ersatzverbindungen, „Verbindungen testen“, „Tailscale Geräte“, „Anheften“, „Lösen“ und „Verbindung prüfen“. Die Suche öffnet den passenden Tab, scrollt zur Option und hebt sie kurz hervor. Welche Updateoptionen erscheinen, hängt vom installierten Build ab. Der Index enthält nur feste Bezeichnungen in der Oberflächensprache und auf Englisch. Persönliche Daten bleiben außen vor.

Auf Macs mit eingebauter Batterie zeigen Systemmonitor, Menüleistenanzeigen und Only Control den Ladestand, den Ladezustand und die vom System geschätzte Restzeit.

### Batteriezustand (seit 3.17.0)

Öffne den Systemmonitor im Menüleistenfenster oder in Only Control und klicke ab 3.17.1 auf die Überschrift **Batteriezustand**, um die Details ein- oder auszublenden. Die ganze Titelzeile ist auch im Kompaktmodus anklickbar. Falls die Karte fehlt, aktiviere „Batterie“ unter Einstellungen → Systemmonitor → Übersicht.

- **Geschätzte maximale Kapazität** vergleicht die von der Batterie gemeldete Kapazität mit der Auslegungskapazität. Der Wert ist auf 100 % begrenzt und kann von den Systemeinstellungen abweichen. Die Karte zeigt auch Ladezyklen, Batterietemperatur und die vom Netzteil gemeldete verfügbare Leistung an.
- **Nettoleistung der Batterie** ist beim Laden positiv und beim Entladen negativ. Das Diagramm hält die letzten 60 Messwerte im Arbeitsspeicher. Ab 3.17.1 erscheinen Pausen und fehlende Messwerte als komprimierte Lücken in der Kurve, ohne Messwerte zu ergänzen. Innerhalb jedes Abschnitts entsprechen die Abstände der tatsächlich verstrichenen Zeit. Aus der Batterie- oder Netzteilleistung allein lässt sich der Gesamtverbrauch des Mac nicht ablesen.

Die Karte erscheint nur auf Macs mit eingebauter Batterie. Fehlende Messwerte werden als „Nicht verfügbar“ angezeigt. Die Daten bleiben auf diesem Mac. Die separate Batterieanzeige in der Menüleiste löst keine zusätzlichen Messungen aus.

![Batteriezustand und Nettoleistung im Kompaktmodus mit Beispieldaten](doc/images/local/de/battery-health.png)

### Tailscale und Dock Preview

- **Tailscale** nutzt den eingerichteten offiziellen Client auch beim Start aus der grafischen App im CLI-Modus. Der Verbindungsschalter und das Kopieren der lokalen IP bleiben verfügbar. Ab 3.10.0 zeigt „Einstellungen → Tailscale → Geräte“ die für das aktive Konto sichtbaren anderen Geräte und ihren Onlinestatus. Du kannst die Tailscale-IP kopieren oder Geräte oben anheften. Die Auswahl wird pro Konto auf diesem Mac gespeichert und ist von der Einstellungssicherung ausgeschlossen.
- **Ab 3.10.1** sind die Tailscale-Einstellungen in Geräte, Konten und Netzwerkeinstellungen unterteilt. Ein Klick auf die IP dieses Macs oder eines anderen Geräts kopiert die Adresse. Die Geräteliste wird alle 10 Sekunden aktualisiert. Angeheftete Geräte stehen oben, innerhalb jeder Gruppe kommen Onlinegeräte zuerst. Im Tailscale-Tab der Menüleiste und von Only Control kannst du Geräte anzeigen und anheften, IP-Adressen kopieren und Verbindungen prüfen. Der Tab ist standardmäßig sichtbar. Unter „Einstellungen → Tabs“ kannst du ihn verschieben oder ausblenden. Die VPN-Verbindung bleibt bestehen.
- „Verbindung prüfen“ testet jeweils ein Gerät möglichst einmal pro Sekunde. Die nächste Messung beginnt erst, wenn die vorige abgeschlossen ist. Tailscale meldet den Onlinestatus. Die Antwort zeigt, ob die Verbindung direkt oder über ein Relay läuft, und nennt gegebenenfalls die DERP-Region. In 3.17.0 steigt das Zeitlimit pro Messung von einer auf drei Sekunden. Antworten ab 1000 ms werden als „Hohe Latenz“ markiert und vollständig mitgezählt. Eine Zeitüberschreitung betrifft nur die jeweilige Messung. CLI-Fehler erscheinen separat.
- Die letzten 30 Versuche umfassen Antworten und Zeitüberschreitungen. Ihr Anteil an Zeitüberschreitungen berücksichtigt keine CLI-Fehler. Der Direktanteil bezieht sich auf alle Antworten. Der Verlauf sowie aktuelle, mittlere, niedrigste und höchste Latenz beruhen auf gültigen Antworten. Jitter ist der Mittelwert der absoluten Latenzunterschiede aufeinanderfolgender Antworten. Eine Zeitüberschreitung unterbricht die Reihe. **Dieser Test kann den Videopaketverlust von Moonlight nicht messen.**
- „Test stoppen“ behält die Ergebnisse. „Prüfung neu starten“ beginnt eine neue Messreihe. Beim Verlassen des Gerätetabs, beim Kontowechsel oder beim Trennen der Verbindung endet der Test. „Anonymisierte Diagnose kopieren“ übernimmt Status, Statistik und aktuelle Relay-Region. Namen, Konten, IP-Adressen und Befehlsausgaben bleiben außen vor.
- **Dock Preview:** Fahre mit dem Zeiger über eine Dock-App, um deren Fenster anzusehen und auszuwählen; die Vorschaubreite ist einstellbar. Local verbessert die Fensterzuordnung über Spaces hinweg und verwirft transparente Aufnahmen. Die Verfügbarkeit hängt von Berechtigungen und Fensterzustand ab.

![Tailscale mit einer Relay-Antwort nach 2821 ms und zwei Zeitüberschreitungen in den Beispieldaten](doc/images/local/de/tailscale.png)

### Datenträger gezielt auswerfen

Öffne unten in Einstellungen → Integriert die „Einstellungen zum Auswerfen“ oder suche nach `DMG`. Mit „Nur Disk-Images auswerfen (DMG)“ begrenzt du die Auswahl. Schließt du ein Volume aus, sind alle Volumes auf demselben physischen Datenträger auch nach erneutem Anschließen geschützt. Gespeicherte Ausnahmen kannst du auch offline entfernen. Einstellungen, Menüleiste, Only Control und Tastenkürzel verwenden dieselben Regeln. Fehler wie ein belegtes Volume werden pro Datenträger angezeigt. Das Auswerfen wird nie erzwungen.

![Die Suche nach DMG hebt die Auswurfoptionen und Ausnahmen hervor](doc/images/local/de/disk.png)

### Zweite Zeile für ausgeblendete Menüleistensymbole

Ab macOS 15 bietet Local 3.13.0 in den Einstellungen zum Ausblenden von Menüleistensymbolen die Option **Ausgeblendete Symbole in einer zweiten Zeile anzeigen**. Erlaube den Zugriff auf die Bedienungshilfen. Ein Rechtsklick auf das Trennsymbol blendet die Symbole links davon aus. Ein Linksklick öffnet oder schließt die zweite Zeile. Klicke auf ein Symbol, um sein Menü zu öffnen. Esc schließt das Fenster. Ein Rechtsklick auf das OnlySwitch-Hauptsymbol zeigt alle Symbole wieder an. Mit dem Stift änderst du nur die Reihenfolge in der zweiten Zeile.

Standardmäßig erscheinen die App-Symbole. **Originalsymbole der Menüleiste verwenden** benötigt die Berechtigung zur Bildschirmaufnahme. Blende die Symbole danach einmal ein und wieder aus. Unter macOS 27 zeigt die Zeile Momentaufnahmen und kann auch Systemeinträge wie Ton und WLAN enthalten. Bleibt das Hauptsymbol oder das Trennsymbol verschwunden, blendet OnlySwitch alle Symbole ein und pausiert das automatische Ausblenden, bis du sie manuell ausblendest.

### Stream Deck

Version 3.15.0 enthält ein separates Local-Plugin. Starte Local und Stream Deck 7.1 oder neuer auf demselben Mac unter demselben Benutzerkonto. Lade `local.onlyswitch.streamdeck.streamDeckPlugin` von der [Local-Veröffentlichungsseite](https://github.com/hoogrey/OnlySwitch/releases/latest) herunter und installiere es per Doppelklick. Ziehe **OnlySwitch Local → Toggle Switch** auf eine Taste und wähle „Ruhezustand verhindern“, „Dunkelmodus“ oder „Schreibtischsymbole ausblenden“. Die Tasten zeigen den aktuellen Status und aktualisieren ihn jede Sekunde. Eine eigene Plugin-Kennung und ein separater Verbindungsordner erlauben den parallelen Betrieb mit dem offiziellen Plugin. Siehe die [Stream-Deck-Anleitung](StreamDeck/README.md).

### Hintergrundaktivität und Leistung

Ab 3.12.0 wird das Fenster des Desktop-Haustiers erst beim ersten Aktivieren erstellt. Beim Schließen eines Panels enden dessen Aktualisierungen für Schalterliste, Systemmonitor und Lautstärkemixer. Menüleistenanzeigen und Radiowiedergabe laufen weiter. Night Shift, Keep Awake und die automatische Abdunklung verwenden Timer nur bei Bedarf. Die Dock-Vorschau prüft seltener, wenn der Zeiger abseits des Docks ruht. Beim regulären Aktualisieren der Tailscale-Geräte liefert eine Statusabfrage sowohl den Verbindungsstatus als auch die Geräteliste.

### Berechtigungen und Start

Einstellungen → Funktionen und Berechtigungen zeigt weiterhin den Status für Bildschirmtest und -reinigung sowie Dock Preview. Die Seite berücksichtigt die macOS-Version und die aktivierten Funktionen. Skywalk (ab macOS 26) verwendet die Bildschirmaufnahme. Zum Bedienen von Apps sind Bedienungshilfen erforderlich, für die Spracheingabe zusätzlich das Mikrofon. Die zweite Reihe ausgeblendeter Menüleistensymbole (ab macOS 15) benötigt Bedienungshilfen. Für die optionale Vorschau der Originalsymbole ist auch die Bildschirmaufnahme erforderlich.

Die Prüfung liest den von macOS gemeldeten Status, ohne eine Freigabe anzufordern. Du kannst erneut prüfen oder den passenden Bereich der Systemeinstellungen öffnen. Bluetooth-Geräte werden erst abgefragt, wenn Bluetooth bereit ist, um Blockierungen beim Start zu reduzieren.

In 3.9.2 bleibt die Software-Abdunklung beim Wechsel zwischen Spaces und beim Wechsel in den Vollbildmodus erhalten (#240). Bei der Bildschirmreinigung erscheint das × wieder, sobald der Zeiger in die linke obere Ecke zurückkehrt. Beim ersten Start nach einem Update prüft Local die Berechtigungen, ohne Zugriff anzufordern. Der ausblendbare Hinweis im Bedienfeld führt zu den betroffenen Funktionen und zur erneuten Freigabe in den Systemeinstellungen.

Ab macOS 27 nutzt das Ausblenden von Menüleistensymbolen den nativen Systemmechanismus und benötigt beim ersten Einklappen die Berechtigung für Bedienungshilfen. Die Integration verwendet eine private API und kann nach einem macOS-Update ausfallen. Ohne Berechtigung oder bei nicht verfügbarer Integration bleibt die Menüleiste unverändert. Währenddessen blendet macOS auch „Jetzt läuft“ und einige andere Systemsymbole aus; OnlySwitch kann sie nicht einzeln ausnehmen.

![Funktionen und Berechtigungen in OnlySwitch Local](doc/images/local/de/permissions.png)

## Weitere Funktionen

Local enthält auch häufig genutzte Funktionen des Originalprojekts, die in den Einstellungen ausgewählt und konfiguriert werden können:

| Funktion | Verwendung |
| --- | --- |
| Schalter und Automatisierung | Systemeinstellungen ändern sowie Kurzbefehle, Evolutions und Zeitpläne ausführen |
| Lautstärkemixer | App-Lautstärken steuern; Equalizer pro App benötigen macOS 14.4 oder neuer |
| Displays und Systemmonitor | Helligkeit unterstützter Displays einstellen und Systemstatus anzeigen |
| Notch ausblenden | Ein schwarzer Streifen verdeckt die Notch, ohne das Hintergrundbild zu verändern; beim Beenden der App verschwindet er |
| Bildschirmfotos und Aufnahmen | Aufnahmen sammeln und ansehen sowie Bildschirmfotos bearbeiten |
| Browser und Werkzeuge | Lesezeichen öffnen und etwa App Uninstaller oder Xcode Cleaner verwenden |

Einige Funktionen benötigen macOS-Berechtigungen, externe Apps oder Netzwerkdienste. Das Local-Paket enthält weder Only Widget noch Funktionen, die den privilegierten Hilfsprozess benötigen.

## Installation und Updates

Der aktuelle Quellcode ergibt **3.19.0 (Build 352)**. Die Downloadseite enthält die zuletzt veröffentlichte Version. Die veröffentlichten Pakete unterstützen **macOS 14 oder neuer** auf Apple silicon und Intel.

1. Öffne die [aktuelle Local-Version](https://github.com/hoogrey/OnlySwitch/releases/latest) und lade unter Assets das DMG oder ZIP herunter. Dort liegt auch `SHA256SUMS.txt`.
2. Ziehe **Only Switch Local.app** in „Programme“ und starte die App. Sie kann neben der offiziellen App installiert werden.
3. Klicke auf das Menüleistensymbol, wähle Schalter und Tabs in den Einstellungen und erteile Berechtigungen für die genutzten Funktionen bei Bedarf.

**Beim Upgrade von 3.10.1 oder früher** ist einmalig eine manuelle Installation erforderlich. Lade 3.11.0 oder neuer von der Veröffentlichungsseite herunter, beende Local und ersetze die App.

Ab 3.11.0 kannst du in signierten Local-Versionen unter **Einstellungen → Allgemein → Updates** nach stabilen Versionen suchen, den Zeitpunkt der letzten Prüfung und den Versionsverlauf ansehen oder GitHub für einen manuellen Download öffnen. Die automatische Suche läuft beim Start und anschließend stündlich. Zwischen Erinnerungen für denselben Build liegen mindestens 24 Stunden. Du kannst die Versionshinweise lesen, eine Version überspringen oder dich später erinnern lassen. Bei einer manuellen Suche erscheinen auch übersprungene Versionen.

Automatische Downloads sind standardmäßig deaktiviert. Wenn du sie einschaltest, prüft Local das ZIP-Archiv im Hintergrund und speichert es zwischen. Erst nach deiner Bestätigung wird die App beendet, ersetzt und neu gestartet. Dazu müssen ein signierter Appcast und das passende ZIP-Archiv auf der Veröffentlichungsseite verfügbar sein. Bei einem fehlgeschlagenen oder abgebrochenen Download oder einer ungültigen Signatur bleibt die installierte App erhalten.

Ab 3.9.2 verwenden die Pakete ein festes selbstsigniertes Zertifikat ohne Apple-Notarisierung. Beim ersten Update von einer älteren Version müssen Berechtigungen eventuell erneut erteilt werden. Spätere Versionen behalten dieselbe Signaturidentität. Ob Berechtigungen erhalten bleiben, entscheidet macOS. Eine Zertifikatsinstallation ist nicht erforderlich.

![Über-Seite von OnlySwitch Local](doc/images/local/de/about.png)

*Die Über-Seite in Local 3.19.0 (Build 352) zeigt die installierte Version und den Versionsverlauf zum Aufnahmezeitpunkt vor der Veröffentlichung.*

## Daten und Migration

Local verwendet die eigene Bundle-ID `local.OnlySwitch`, das URL-Schema `onlyswitch-local` sowie separate Einstellungen, Schlüsselbunddienste und App-Daten. Die Datenbank liegt unter `~/Library/Application Support/OnlySwitchLocal/onlyswitch.sqlite`. Daten der offiziellen App werden nicht automatisch übernommen.

Unterstützte Einstellungen lassen sich in der offiziellen App unter **Einstellungen → Allgemein → Backup** exportieren und in Local importieren. Funktionen mit eigenen Backup-Befehlen können separat migriert werden. Bei externen Konten ist eine erneute Anmeldung nötig. Details stehen in der [Build- und Migrationsanleitung](doc/local-build.md).

## Aus dem Quellcode bauen

Installiere auf einem Apple-silicon-Mac die vom Projekt benötigte Xcode-Version und Python 3.9 oder neuer. Führe dann im Repository-Hauptverzeichnis aus:

```sh
Scripts/build-local-onlyswitch.sh --ad-hoc
```

Dieser Befehl erstellt eine ad hoc signierte Entwicklungsversion unter `build/local/Only Switch Local.app`. Für die Veröffentlichung wird `--ad-hoc` weggelassen. Das Skript prüft dann das festgelegte Signaturzertifikat. Details stehen in der [Build-Anleitung](doc/local-build.md).

## Projekt und Lizenz

Der Branch `main` dieses Repositorys pflegt OnlySwitch Local und übernimmt bei Bedarf Änderungen aus dem Originalprojekt. Danke an [jacklandrins OnlySwitch](https://github.com/jacklandrin/OnlySwitch) und dessen Mitwirkende. Das Projekt steht unter der [MIT License](LICENSE); der ursprüngliche Copyright-Hinweis bleibt dort erhalten.

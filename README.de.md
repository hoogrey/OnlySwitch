# OnlySwitch Local

[简体中文](README.md) · [English](README.en.md) · **Deutsch**

OnlySwitch Local ist ein macOS-Menüleistenprogramm auf Grundlage von [OnlySwitch](https://github.com/jacklandrin/OnlySwitch). Es vereint Schalter, Radio, Audiosteuerung und Systemwerkzeuge in einer anpassbaren Oberfläche. Die Local-Ausgabe verwendet eine eigene App-Identität und eigene Daten und ergänzt ausgewählte Funktionen des Originalprojekts um separat gepflegte Änderungen.

[Local herunterladen](https://github.com/hoogrey/OnlySwitch/releases/latest) · [Versionsverlauf](https://github.com/hoogrey/OnlySwitch/releases) · [Lokale Build-Anleitung](doc/local-build.md)

## Local im Überblick

### Anpassbare Steuerung

Auf der Seite Only Control lassen sich Module hinzufügen, entfernen, anordnen und in der Größe ändern; das Layout wird gespeichert. Schalter, Kurzbefehle, Lautstärke, Helligkeit, Medien und Systemstatus können zusammen angezeigt werden. Die Seite basiert auf dem Originalprojekt; Local ergänzt Anpassungen für unterschiedlich große Kacheln, CPU/GPU und mehrere Laufwerke sowie für die Fensterreihenfolge und Klicks auf das Menüleistensymbol.

![Anpassbares Kontrollpanel von OnlySwitch Local](doc/images/local/controls.png)

*Aufnahme aus Local 3.9.0 mit chinesischer Oberfläche. Die Tailscale-Adresse ist unkenntlich gemacht.*

### Radio und Audio

Im Radio-Tab der Menüleistenliste oder von Only Control lassen sich favorisierte Sender abspielen und wechseln sowie die Lautstärke einstellen. Nach einer Unterbrechung oder dem Ende der Wiedergabe versucht die App automatisch eine erneute Verbindung. Ein optionaler Leuchteffekt am unteren Rand folgt dem tatsächlichen Audiospektrum. Local koordiniert die Wiedergabesitzungen von Radio und Apple Music; Radio und Hintergrundgeräusche lassen sich unabhängig voneinander aktivieren. Radio benötigt eine Netzwerkverbindung.

![Radioseite von OnlySwitch Local, chinesische Oberfläche](doc/images/local/radio.png)

### Tailscale und Dock Preview

- **Tailscale:** Ruft den offiziellen Client beim Start aus der grafischen App im CLI-Modus auf. Die Tailscale-Adresse des verbundenen Macs lässt sich kopieren, ohne das VPN umzuschalten. Installiere und konfiguriere zuerst den offiziellen Tailscale-Client.
- **Dock Preview:** Fahre mit dem Zeiger über eine Dock-App, um deren Fenster anzusehen und auszuwählen; die Vorschaubreite ist einstellbar. Local verbessert die Fensterzuordnung über Spaces hinweg und verwirft transparente Aufnahmen. Die Verfügbarkeit hängt von Berechtigungen und Fensterzustand ab.

### Berechtigungen und Start

Die Seite „Funktionen und Berechtigungen“ zeigt den vom System gemeldeten Status für Bedienungshilfen und Bildschirmaufnahme bei Bildschirmtest und -reinigung sowie Dock Preview und verlinkt zu den Systemeinstellungen. Sie kann Berechtigungen nicht erteilen und die Funktion nicht in jedem Fall garantieren. Bluetooth-Geräte werden erst abgefragt, wenn Bluetooth bereit ist, um Blockierungen beim Start zu reduzieren.

In 3.9.2 bleibt die Software-Abdunklung beim Wechsel zwischen Spaces und beim Wechsel in den Vollbildmodus erhalten (#240). Bei der Bildschirmreinigung erscheint das × wieder, sobald der Zeiger in die linke obere Ecke zurückkehrt. Beim ersten Start nach einem Update prüft Local die Berechtigungen, ohne Zugriff anzufordern. Der ausblendbare Hinweis im Bedienfeld führt zu den betroffenen Funktionen und zur erneuten Freigabe in den Systemeinstellungen.

Ab macOS 27 nutzt das Ausblenden von Menüleistensymbolen den nativen Systemmechanismus und benötigt beim ersten Einklappen die Berechtigung für Bedienungshilfen. Die Integration verwendet eine private API und kann nach einem macOS-Update ausfallen. Ohne Berechtigung oder bei nicht verfügbarer Integration bleibt die Menüleiste unverändert. Währenddessen blendet macOS auch „Jetzt läuft“ und einige andere Systemsymbole aus; OnlySwitch kann sie nicht einzeln ausnehmen.

![Funktionen und Berechtigungen in OnlySwitch Local, chinesische Oberfläche](doc/images/local/permissions.png)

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

Aktuelle Version: **3.9.2 (Build 336)**. Die veröffentlichten Pakete unterstützen **macOS 14 oder neuer** auf Apple silicon und Intel.

1. Öffne die [aktuelle Local-Version](https://github.com/hoogrey/OnlySwitch/releases/latest) und lade unter Assets das DMG oder ZIP herunter. Dort liegt auch `SHA256SUMS.txt`.
2. Ziehe **Only Switch Local.app** in „Programme“ und starte die App. Sie kann neben der offiziellen App installiert werden.
3. Klicke auf das Menüleistensymbol, wähle Schalter und Tabs in den Einstellungen und erteile Berechtigungen für die genutzten Funktionen bei Bedarf.

Die App prüft stabile Veröffentlichungen dieses Forks und kann deren Seite zum manuellen Herunterladen und Installieren öffnen. Beende Local vor dem Ersetzen in „Programme“. Ab 3.9.2 verwenden die Pakete ein festes selbstsigniertes Zertifikat ohne Apple-Notarisierung. Beim ersten Update von einer älteren Version müssen Berechtigungen eventuell erneut erteilt werden. Spätere Versionen behalten dieselbe Signaturidentität. Ob Berechtigungen erhalten bleiben, entscheidet macOS. Eine Zertifikatsinstallation ist nicht erforderlich.

![Über-Seite von OnlySwitch Local, chinesische Oberfläche](doc/images/local/about.png)

*Die Über-Seite der installierten Local-App mit App-Name und Build-Nummer.*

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

<p align="center">
  <img src="docs/screenshots/banner.jpg" alt="PeakLog Banner" width="100%" />
</p>

<h1 align="center">PeakLog</h1>

<p align="center">
  <strong>Native iOS Fitness-, Ernährungs-, Wellness- &amp; Live-Herzfrequenz-App</strong><br/>
  100 % lokal (SQLite/GRDB) · Dynamic Island · Apple Health · Kein Abo · Keine Cloud-Pflicht
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Version-0.23.0-34C759?style=for-the-badge" alt="Version 0.23.0" />
  <img src="https://img.shields.io/badge/iOS-16.5%2B-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="iOS 16.5+" />
  <img src="https://img.shields.io/badge/Swift-5%20%7C%20SwiftUI-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 5 SwiftUI" />
  <img src="https://img.shields.io/badge/Database-GRDB%20%2F%20SQLite-003B57?style=for-the-badge&logo=sqlite&logoColor=white" alt="SQLite GRDB" />
  <img src="https://img.shields.io/badge/IPA-TrollStore%20%26%20Sideload-5856D6?style=for-the-badge" alt="TrollStore & Sideload IPA" />
  <a href="https://github.com/lukaswalzik/PeakLog/actions/workflows/build-ipa.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/lukaswalzik/PeakLog/build-ipa.yml?branch=main&style=for-the-badge&label=IPA%20Build" alt="IPA Build Status" />
  </a>
</p>

<p align="center">
  <a href="#vorschau">Vorschau</a> ·
  <a href="#auf-einen-blick">Highlights</a> ·
  <a href="#funktionsumfang">Features</a> ·
  <a href="#installation-trollstore--standard-sideloading">Installation</a> ·
  <a href="#live-herzfrequenz--oura-ring">Live-HF &amp; Oura</a> ·
  <a href="#tech-stack--architektur">Architektur</a>
</p>

---

## Neu in v0.23.0 (Build 29)

- Im Training übernimmt ein Tipp auf „Vorher“ Gewicht und Wiederholungen. Im Übungsmenü lassen sich die offenen Arbeitssätze gemeinsam ausfüllen.
- Antippen oder horizontales Ziehen zeigt die Einzelwerte für Kraft, Gewicht, Workout-Puls und Oura-Trends.
- Gewichtseinträge und Cardio-Pläne haben einen direkten Bearbeiten-Button. Menüs öffnen Dialoge unter iOS 16.5 zeitversetzt.
- Der Testplan StrongTracker prüft SQLite-Migrationen, Trainingsberechnungen, Backups, Strong-CSV und kombinierte Workouts in einer In-Memory-Datenbank. GitHub Actions führt ihn vor dem TrollStore-Build aus.

## Vorschau

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/active-workout.jpg" alt="Aktives Workout mit Live-Herzfrequenz" width="260" /><br/>
      <sub><b>Aktives Training &amp; Live-Puls</b><br/>Apple Health / UDP-HF, Sparkline, Progression, RIR, PR-Badges &amp; Pausentimer</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/nutrition-ai.jpg" alt="Ernährung, Makros &amp; KI-Scanner" width="260" /><br/>
      <sub><b>Ernährung &amp; KI-Scanner</b><br/>Kalorien, Makros, Mistral-Foto/Barcode, Wasser &amp; Supplements</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/analytics-oura.jpg" alt="Fortschritt, HF-Verlauf &amp; Oura Ring" width="260" /><br/>
      <sub><b>Analyse, HF-Charts &amp; Oura Ring</b><br/>Readiness, Schlaf, HRV, Puls-Kurve, HF-Zonen &amp; 1RM-Trends</sub>
    </td>
  </tr>
</table>

---

## Auf einen Blick

<table>
  <tr>
    <td width="50%" valign="top">
      <b>🏋️ Krafttraining &amp; Progression</b><br/>
      Routinen, Deload-Modus, RIR &amp; Supersätze, interaktiver Scheibenrechner, Double-Progression, Live-PRs, 100 illustrierte Übungen, Multi-Gym-Support sowie vollständiges Bearbeiten &amp; Nachtragen vergangener Workouts.
    </td>
    <td width="50%" valign="top">
      <b>❤️ Live-Puls, Cardio &amp; Dynamic Island</b><br/>
      Echtzeit-Herzfrequenz via Apple Health (inkl. Background Delivery) oder lokalem UDP-Stream – direkt in der <b>Dynamic Island</b> für Krafttraining &amp; minimierbares Live-Cardio, inkl. kombinierter Kraft+Cardio-Workouts.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>🥗 Ernährung, Hydration &amp; KI-Scanner</b><br/>
      Makro- &amp; Mikronährstoffe, Barcode-Scanner &amp; Open Food Facts, adaptiver TDEE, Wasser &amp; Supplements – plus optionaler <b>Mistral KI-Assistent</b> (Vision-Foto-Scan, Freitext-Logging, Rezept-Chef &amp; Coach).
    </td>
    <td width="50%" valign="top">
      <b>💍 Wellness, Oura Ring &amp; Datenschutz</b><br/>
      Oura Ring API v2 (OAuth2 + PKCE), Live Sauna- &amp; Kälte-Timer, Körperfortschritt mit Vorher/Nachher-Slider &amp; US-Navy-KFA, Strong-CSV-Import, 5 Farb-Themes und 100 % lokales JSON-Komplett-Backup.
    </td>
  </tr>
</table>

---

## Funktionsumfang

### 🏋️ Krafttraining, Dynamic Island & Widgets
- **Dynamic Island & Sperrbildschirm (`ActivityKit`):** Live-Herzfrequenz (BPM + HF-Zone), laufender Timer, Pausentimer-Countdown, aktuelle Übung bzw. Cardio-Zielzeit & Zielzonen-Coaching – sowohl für **Krafttraining** als auch **Live-Cardio**, inkl. Minimal-Ansicht neben Musik/YouTube und 1-Tap-Sprung zurück ins Training.
- **Home-Screen & Sperrbildschirm Widgets (`WidgetKit`):**
  - *Ernährung & Makros* (Klein, Mittel + Sperrbildschirm-Ring, -Rechteck & -Inline)
  - *Training & Streak* (Wochen-Streak, 7-Tage-Aktivität, Wochenvolumen, Level, Readiness & nächste Routine)
  - *Wasser & Supplements* (Trinkziel-Fortschritt & abgehakte Supplements heute)
- **Routinen & Deload-Modus:** Eigene Trainingspläne erstellen, sortieren, per Deload-Modus (−20 % Gewicht, reduziertes Volumen) starten oder direkt per **1-Tap „Als Routine speichern“** aus jedem abgeschlossenen Training erzeugen.
- **Aktives Logging & Scheibenrechner:** Satztypen (`Arbeitssatz`, `Aufwärmsatz`, `Dropset`, `Muskelversagen`), **RIR-Tracking**, **Supersätze**, Aufwärmsatz-Generator, schnelles Ersetzen besetzter Geräte und **interaktiver Plate Calculator** mit Hantel-Vorschau, Gym-Scheiben-Setup & Aufwärm-Leiter.
- **Smart Progression & Pausentimer:** Automatische Double-Progression-Empfehlungen, Live-PR-Erkennung (Epley-1RM), immer sichtbare Pausentimer-Leiste mit Schnellstart-Presets (`60s / 90s / 2m / 3m`) sowie `-15s / +30s / Überspringen`-Steuerung und lokalen Benachrichtigungen.
- **Verlauf, Bearbeiten & Nachtragen:** Verlaufssuche, vollständiges Bearbeiten vergangener Workouts, nachträgliches Eintragen (inkl. 1-Tap-Vorbefüllung aus Routine) und teilbare **Workout-Recap-Cards**.
- **Multi-Gym & Übungsbibliothek:** Mehrere Studios/Homegyms mit eigenen Setup-Notizen, **100 integrierte Übungs-Illustrationen** (Plate-Loaded-Maschinen, Multipresse, Kabelzug, Freihantel & Körpergewicht) + eigene Übungsfotos.

### ❤️ Live-Herzfrequenz (Apple Health & UDP) & Cardio
- **Apple Health (`HealthKit` + Background Delivery):** Echtzeit-Herzfrequenz-Streaming (z. B. von Apple Watch oder AirPods HF Bridge) inkl. Hintergrund-Zustellung für aktuelle BPM in der Dynamic Island, Tagesübersicht (Schritte, Aktivitätskalorien, Ruhepuls, HRV), 1-Tap-Gewichtsimport und Export abgeschlossener Kraft- & Cardio-Workouts.
- **Lokaler UDP-HF-Empfänger (`127.0.0.1:49153`):** Dual-Stack IPv4/IPv6-Empfänger für UTF-8 ASCII-BPM (`30–240`) inkl. integriertem Selbsttest & Roh-Diagnose.
- **Live-Puls im Krafttraining:** Anzeige in Toolbar, Banner, Dynamic Island & eigener Live-HF-Karte mit aktueller HF-Zone, Ø-/Max-Puls und Echtzeit-Sparkline – inklusive gespeicherter **Swift-Charts-Pulskurve** & HF-Zonen-Verteilung im Verlauf.
- **Minimierbarer Live-Cardio-Timer:** 10 Sportarten, 5 Herzfrequenzzonen (`Z1–Z5`) mit **Auto-Zonen-Umschaltung**, minimierbares Floating-Banner in der App, exaktes Wall-Clock-Tracking + HealthKit-HF-Backfill im Hintergrund sowie Dynamic Island Live Activity.
- **Kombinierte Kraft- & Cardio-Workouts:** Krafttraining + anschließendes Cardio lassen sich als **ein gemeinsames Training** verknüpfen (automatisch nach dem Krafttraining, per 1-Tap im Recap oder nachträglich im Trainingsdetail) – übersichtlich in einer Detailansicht ohne Doppelzählung.
- **Cardio-Trainingspläne:** Eigene Pläne erstellen, bearbeiten & duplizieren (inkl. vorinstalliertem **Zone-2 Grundfitness-Starterplan**), Wochenziel-Fortschritt und 1-Tap-Start in den Live-Timer mit Zielzeit-Balken & Zielzonen-Coaching.

### 🥗 Ernährung, Hydration & Mistral KI *(optional)*
- **Makros & Mikros:** Kalorien, Protein, Kohlenhydrate, Fett, Ballaststoffe, Zucker, Salz, Vitamin C, Kalzium und Eisen.
- **Schnelles Logging:** **Open Food Facts**-Suche, **Barcode-Scanner**, eigene Lebensmittel, Favoriten, gespeicherte Mahlzeiten, Tages-Templates & „Mahlzeit von gestern kopieren“.
- **Bedarf, Wasser & Supplements:** Mifflin-St-Jeor-Rechner, **adaptiver TDEE** aus Gewichts- & Kalorienverlauf, 7-Tage-Trend, täglicher Wasser-Tracker und abhakbare Supplement-Liste.
- **Mistral KI-Assistent *(Bring Your Own Key)*:**
  - *Vision Foto-Scanner:* 1-Tap-Kamera-Scan für Teller & Nährwertetiketten (OCR) mit Portions-Skalierer (`0,5×–2×`) & Inline-Bearbeitung je Zutat.
  - *Freitext-Logging & Rezept-Chef:* Mahlzeiten in natürlicher Sprache erfassen oder Rezepte passend zu den offenen Rest-Makros vorschlagen lassen.
  - *KI-Coach & Trainingsplan-Generator:* Trainings-/Ernährungsanalysen, Post-Workout-Feedback & komplette Trainingspläne per 1-Tap als Routinen speicherbar.

### 💍 Wellness, Oura Ring, Design & Fortschritt
- **Themes & Erscheinungsbild:** Umschaltbar zwischen **Hell**, **Dunkel** und **System** sowie **5 Farb-Themes** (*Liquid Blue*, *Obsidian Minimal*, *Emerald Vitality*, *Sunset Ember*, *Royal Violet*) und optionalem Fokus-Startbildschirm.
- **Oura Ring (API v2 · OAuth2 + PKCE):** Synchronisiert Readiness, Schlaf, HRV, Ruhepuls, Schritte, Aktivität, Stress, SpO2 & Workouts per OAuth2 (`S256` PKCE, automatische Token-Rotation) inkl. direkter Setup-Hilfe für `developer.ouraring.com`.
- **Sauna & Kälte-Tracker:** **Live Sauna-Timer** (Hitze-/Abkühlphasen, Gang-Zähler, Live-Puls inkl. Hochpuls-Hinweis & +500 ml Wasser-Bonus) sowie manuelles Logging (Finnisch, Bio, Dampfbad, Infrarot, Kaltdusche/Eisbad & 8-Wochen-Diagramm).
- **Körperfortschritt & Analyse:** Gewicht & Körpermaße mit **US-Navy-KFA & FFMI**, **interaktiver Vorher/Nachher-Wisch-Slider** & teilbare Transformation Card, 1RM-Trends, wöchentliche Muskel-Heatmap, Kraftstandards, **PeakLog Wrapped**, Trainingskalender, XP/Streaks & Meilensteine.

### 🔒 Datenschutz, Import & Backup
- **100 % Local-First:** Alle Daten liegen ausschließlich lokal in SQLite auf deinem iPhone; API-Keys/OAuth-Tokens verlassen das Gerät nur bei direkter Nutzung der jeweiligen Schnittstelle (Mistral / Oura / Open Food Facts).
- **Strong-App CSV-Import:** Direkter Umstieg aus der Strong-App (`strong.csv`, v5 & v6, DE/EN, `,` oder `;`, kg & lbs) mit Vorschau, Übungszuordnung, RPE→RIR-Konvertierung & Duplikat-Schutz.
- **JSON-Komplett-Backup:** Vollständiger Export & Import aller Trainings-, Ernährungs-, Herzfrequenz- und Wellness-Daten (optional inkl. aller Übungs- und Fortschrittsfotos).

---

## Installation (TrollStore & Standard-Sideloading)

### Option 1: Vorgefertigte `.ipa` aus GitHub Actions

1. Öffne **[Actions → Build Unsigned IPA](https://github.com/lukaswalzik/PeakLog/actions/workflows/build-ipa.yml)** und wähle den letzten grünen Lauf.
2. Lade das passende Artifact herunter und entpacke die `.zip`-Datei:

| Artifact | Gedacht für | HealthKit & Background HR | Dynamic Island & Widgets | Kostenlose Apple-ID |
| :--- | :--- | :---: | :---: | :---: |
| **`PeakLog-ipa`** | **TrollStore** / bezahlter Apple Developer Account | ✅ | ✅ | ❌ |
| **`PeakLog-Sideload-ipa`** | **Sideloadly / SideStore / AltStore** *(iOS 16–26+)* | ❌ *(entfernt für Free-ID)* | ❌ *(PlugIns entfernt)* | ✅ |

> [!IMPORTANT]
> **Updates unter TrollStore:** Die feste Bundle-ID `com.local.strongtracker` bleibt bei jedem Release unverändert. Beim Drüberinstallieren bleiben deine lokale SQLite-Datenbank, Fotos, Routinen und Einstellungen vollständig erhalten.

> [!NOTE]
> **Hinweis zum Standard-Sideloading:** Aktiviere auf dem iPhone unter *Einstellungen → Datenschutz & Sicherheit → Entwicklermodus* den Entwicklermodus und vertraue deiner Apple-ID unter *Einstellungen → Allgemein → VPN & Geräteverwaltung*. Empfohlene Tools sind **Sideloadly**, **SideStore** oder **AltStore** *(bei iLoader kann der „Import IPA“-Modus aktuell aufgrund eines bekannten Signierungs-Bugs zu sofortigen App-Abstürzen führen)*.

### Option 2: Selbst mit XcodeGen bauen (macOS)

Voraussetzungen: macOS mit Xcode (iOS 16.5+ SDK) und [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
git clone https://github.com/lukaswalzik/PeakLog.git
cd PeakLog

brew install xcodegen
xcodegen generate
open StrongTracker.xcodeproj
```

---

## Live-Herzfrequenz & Oura Ring

- **Apple Health:** Unter **Profil → Apple Health** verbinden. Eingehende Herzfrequenz-Samples (z. B. Apple Watch oder AirPods HF Bridge) erscheinen live im Workout, im Cardio-Timer und in der Dynamic Island.
- **Lokaler UDP-Stream (optional):** Lauscht auf `0.0.0.0:49153` & `[::]:49153` (UTF-8 ASCII-BPM `30–240`, inkl. 1-Tap-Selbsttest unter **Profil → Live-Herzfrequenz (UDP)**):

```bash
printf "132" | nc -u -w1 127.0.0.1 49153
```

- **Oura Ring (API v2):** Unter [developer.ouraring.com](https://developer.ouraring.com) eine persönliche OAuth2-App anlegen (Redirect URI: `strongtracker://oura-callback`, Scopes: `Daily`, `Personal`, `Heartrate`, `Workout`, `Session`, `SpO2`), **Client ID** & **Client Secret** unter **Profil → Oura Ring** eintragen und verbinden.

---

## Tech-Stack & Architektur

- **UI:** SwiftUI (strikt kompatibel ab **iOS 16.5**, keine iOS-17+-APIs), `NavigationStack`, `ObservableObject` / `@StateObject` / `@EnvironmentObject`
- **Live Activities & Widgets:** `ActivityKit` + `WidgetKit` Extension (`LiveActivityExtension/`) mit App-Group-Sync (`group.com.local.strongtracker`)
- **Health & Sensorik:** `HealthKit` (`HKAnchoredObjectQuery`, `HKObserverQuery` + Background Delivery, `HKWorkoutBuilder`) & `Darwin` Dual-Stack UDP Socket (`DispatchSourceRead`)
- **Diagramme & Sicherheit:** Swift Charts, `CryptoKit` (OAuth2 PKCE `S256`), Keychain-Speicherung
- **Persistenz:** [GRDB.swift](https://github.com/groue/GRDB.swift) (SQLite mit versionierten Migrationen `v1`–`v17`)
- **Projektverwaltung:** [XcodeGen](https://github.com/yonaskolb/XcodeGen) ([`project.yml`](project.yml)) – keine eingecheckten `.xcodeproj`-Dateien
- **CI/CD:** GitHub Actions ([`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml)) erzeugt bei jedem Push auf `main` automatisch **`PeakLog-ipa`** und **`PeakLog-Sideload-ipa`**

```text
Sources/
├── App/                  # StrongTrackerApp, RootTabView, ActiveWorkoutBanner & ActiveCardioBanner
├── Database/             # AppDatabase, Migrations (v1–v17), SeedData (100 Übungen), SeedFoods
├── Models/               # Workout, HeartRateSample, CardioSession, CardioPlan, Nutrition, Wellness, BackupPayload
├── Services/             # ActiveWorkoutManager, ActiveCardioManager, HealthKitService, HeartRateReceiver,
│                         # WorkoutLiveActivityManager, WidgetDataSyncManager, ThemeManager,
│                         # StrongCSVImportService, MistralAI, OuraService (OAuth2+PKCE), Backup
├── Shared/               # Theme, Formatters, 1RM-Rechner, WorkoutActivityAttributes, PeakLogWidgetSnapshot, UI-Komponenten
└── Features/             # Start, ActiveWorkout, History, Exercises, Cardio, Nutrition, Bodyweight, Wellness, AI, Gyms, Profile

LiveActivityExtension/    # Dynamic Island (Kraft & Cardio + Live-Puls), Lock Screen Live Activity & Home/Lock Screen Widgets
```
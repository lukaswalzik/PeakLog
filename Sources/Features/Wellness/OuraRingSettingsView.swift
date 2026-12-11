import CoreBluetooth
import OuraRingCore
import SwiftUI
import UniformTypeIdentifiers

/// Local Oura Ring Gen3 settings: BLE pairing, Auth-Key, battery-friendly sync,
/// lossless `.obcbin`/JSON backup migration from OuraBLEConsole, and opt-in Apple Health export.
struct OuraRingSettingsView: View {
    @EnvironmentObject private var ouraRingManager: OuraRingManager

    @State private var isShowingImporter: Bool = false
    @State private var importFeedback: String? = nil
    @State private var importError: String? = nil
    @State private var exportedJSONURL: URL? = nil
    @State private var exportedBinaryURL: URL? = nil
    @State private var showResetCursorConfirm: Bool = false
    @State private var ringToResetCursor: KnownRingProfile? = nil

    private var ble: OuraBLEManager { ouraRingManager.bleManager }
    private var hk: HealthKitManager { ouraRingManager.healthKitManager }
    private var healthStore: HealthStore { ouraRingManager.healthStore }
    private var registry: RingRegistryStore { ouraRingManager.ringRegistry }

    var body: some View {
        List {
            if let msg = importFeedback {
                Section {
                    Label(msg, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(.green)
                }
            }
            if let err = importError {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }

            ringConnectionSection
            authKeySection
            syncBehaviorSection
            backupMigrationSection
            appleHealthExportSection
            profileInfoSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Oura Ring Einstellungen")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $isShowingImporter,
            allowedContentTypes: [.json, .data],
            allowsMultipleSelection: false
        ) { result in
            importFeedback = nil
            importError = nil
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let summary = try ouraRingManager.importBackup(from: url)
                    importFeedback = summary.formattedMessage
                } catch {
                    importError = error.localizedDescription
                }
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
        .alert(
            "Sync-Cursor zurücksetzen?",
            isPresented: $showResetCursorConfirm,
            presenting: ringToResetCursor
        ) { ring in
            Button("Zurücksetzen", role: .destructive) {
                registry.resetSyncCursor(for: ring.id)
                if ble.connectedRingId == ring.id {
                    ble.resetSyncCursor()
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { ring in
            Text("Der nächste Sync liest alle im Ring gespeicherten Events von \(ring.alias) erneut aus (Duplikate werden automatisch dedupliziert).")
        }
    }

    // MARK: - 1. Ring Connection & Scanner

    private var ringConnectionSection: some View {
        Section(
            header: Text("Oura Ring (BLE · Lokal)"),
            footer: Text("Bluetooth-Status: \(ble.bluetoothStateDescription). PeakLog nutzt kein dauerhaftes Hintergrund-BLE – die Verbindung wird nach jedem Sync automatisch getrennt.")
        ) {
            HStack {
                Label(ble.connectionState.label, systemImage: ble.connectionState == .connected ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                    .foregroundColor(ble.connectionState == .connected ? .green : .primary)
                Spacer()
                if let battery = ouraRingManager.latestBatteryPercent {
                    Text("\(battery)% Akku")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            if ble.connectionState == .connected {
                HStack {
                    Button {
                        ouraRingManager.syncNow()
                    } label: {
                        Label(ble.isSyncing ? (ble.syncStatusText ?? "Synchronisiere…") : "Jetzt synchronisieren", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(ble.isSyncing)

                    Spacer()

                    Button("Trennen", role: .destructive) {
                        ble.disconnect()
                    }
                }
            } else {
                Button {
                    if ble.isScanning {
                        ble.stopScan()
                    } else {
                        ble.startScan()
                    }
                } label: {
                    HStack {
                        Label(ble.isScanning ? "Suche stoppen" : "Nach Oura Ring scannen", systemImage: "magnifyingglass")
                        Spacer()
                        if ble.isScanning {
                            ProgressView()
                        }
                    }
                }
                .disabled(!ble.isBluetoothPoweredOn)
            }

            if !ble.discoveredPeripherals.isEmpty {
                ForEach(ble.discoveredPeripherals) { device in
                    Button {
                        ble.connect(to: device)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.primary)
                                Text(String(device.id.uuidString.prefix(8)) + (device.rssi.map { " · \($0) dBm" } ?? ""))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Text("Verbinden")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundColor(.accentColor)
                        }
                    }
                }
            }

            if !registry.rings.isEmpty {
                ForEach(registry.rings) { ring in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ring.alias)
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Text("Cursor: \(ring.syncCursor)" + (ring.lastBatteryPercent.map { " · \($0)%" } ?? ""))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Cursor 0") {
                            ringToResetCursor = ring
                            showResetCursorConfirm = true
                        }
                        .font(.caption2)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
        }
    }

    // MARK: - 2. Auth Key

    private var authKeySection: some View {
        Section(
            header: Text("AES-128 Auth-Key"),
            footer: Text("Hinweis: Beim Backup-Import aus OuraBLEConsole wird der Auth-Key aus Sicherheitsgründen nicht mitexportiert. Trage deinen 16-Byte-Hex-Key (32 Zeichen) hier einmalig ein oder teste den Werks-Key.")
        ) {
            SecureField("32 Hex-Zeichen (16 Bytes)", text: Binding(
                get: { ble.authKeyHex },
                set: { ble.authKeyHex = $0 }
            ))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.system(.caption, design: .monospaced))

            HStack {
                Label(
                    ble.isAuthKeyValid ? "Key-Format gültig (16 B)" : "Key fehlt oder ungültig",
                    systemImage: ble.isAuthKeyValid ? "checkmark.seal.fill" : "exclamationmark.circle"
                )
                .font(.caption)
                .foregroundColor(ble.isAuthKeyValid ? .green : .orange)
                Spacer()
                Text(ble.authState.label)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            if ble.connectionState == .connected && ble.isAuthKeyValid {
                Button {
                    ble.autoDetectAuthMode()
                } label: {
                    Label(
                        ble.isAutoDetectingAuthMode ? "Prüfe Auth-Modi…" : "Auth-Modus automatisch testen",
                        systemImage: "wand.and.stars"
                    )
                }
                .disabled(ble.isAutoDetectingAuthMode)
            }
        }
    }

    // MARK: - 3. Sync & Battery

    private var syncBehaviorSection: some View {
        Section(
            header: Text("Sync & Akku-Schonmodus"),
            footer: Text("Im Akku-Schonmodus trennt PeakLog die BLE-Verbindung 1,5 Sekunden nach jedem Sync automatisch. Auto-Sync startet maximal alle 30 Minuten beim Öffnen der App.")
        ) {
            Toggle("Auto-Sync beim App-Start (30 Min.)", isOn: $ouraRingManager.autoSyncOnLaunchEnabled)

            Toggle("Akku-Schonmodus (Auto-Disconnect)", isOn: Binding(
                get: { ble.powerSaverDisconnectAfterSync },
                set: { ble.powerSaverDisconnectAfterSync = $0 }
            ))
        }
    }

    // MARK: - 4. Backup & Migration

    private var backupMigrationSection: some View {
        Section(
            header: Text("Datenübernahme & Oura-Backup"),
            footer: Text("Gespeichert: \(healthStore.rawEvents.count) Roh-Events (\(ByteCountFormatter.string(fromByteCount: healthStore.rawEventsFileSizeBytes, countStyle: .file))) · \(healthStore.dailySummaries.count) Tage. Unterstützt OuraBLEConsole JSON-Backups und direkte .obcbin-Dateien.")
        ) {
            Button {
                isShowingImporter = true
            } label: {
                Label("OuraBLEConsole Backup / .obcbin importieren", systemImage: "square.and.arrow.down")
            }

            Button {
                exportedJSONURL = ouraRingManager.exportBackupJSON()
            } label: {
                Label("Oura JSON-Backup vorbereiten", systemImage: "doc.badge.arrow.up")
            }

            if let jsonURL = exportedJSONURL {
                ShareLink(item: jsonURL) {
                    Label("JSON-Backup teilen (\(jsonURL.lastPathComponent))", systemImage: "square.and.arrow.up")
                        .foregroundColor(.green)
                }
            }

            Button {
                exportedBinaryURL = ouraRingManager.exportBinaryDatabase()
            } label: {
                Label("Kompakte .obcbin-Datenbank vorbereiten", systemImage: "externaldrive.badge.plus")
            }

            if let binURL = exportedBinaryURL {
                ShareLink(item: binURL) {
                    Label(".obcbin teilen (\(binURL.lastPathComponent))", systemImage: "square.and.arrow.up")
                        .foregroundColor(.green)
                }
            }
        }
    }

    // MARK: - 5. Apple Health Export (Cross-Source Protected)

    private var appleHealthExportSection: some View {
        Section(
            header: Text("Apple Health Export (Oura-Daten)"),
            footer: Text("Alle Kategorien sind standardmäßig AUS. PeakLog prüft vor jedem Schreiben alle Apple-Health-Quellen auf bestehende oura_*-IDs (inkl. früherer OuraBLEConsole-Exporte), um Duplikate zuverlässig zu verhindern. Deaktiviere den Health-Export in OuraBLEConsole, wenn PeakLog schreibt.")
        ) {
            Toggle("Schlafphasen exportieren", isOn: Binding(get: { hk.exportSleep }, set: { hk.exportSleep = $0 }))
            Toggle("Herzfrequenz exportieren", isOn: Binding(get: { hk.exportHeartRate }, set: { hk.exportHeartRate = $0 }))
            Toggle("Ruhepuls exportieren", isOn: Binding(get: { hk.exportRestingHeartRate }, set: { hk.exportRestingHeartRate = $0 }))
            Toggle("Schritte exportieren", isOn: Binding(get: { hk.exportSteps }, set: { hk.exportSteps = $0 }))
            Toggle("Aktiv-Kalorien exportieren", isOn: Binding(get: { hk.exportActiveCalories }, set: { hk.exportActiveCalories = $0 }))
            Toggle("SpO2 exportieren", isOn: Binding(get: { hk.exportSpO2 }, set: { hk.exportSpO2 = $0 }))

            if hk.isAnyCategoryEnabled {
                Button {
                    hk.exportSummaries(
                        healthStore.dailySummaries,
                        weightKg: ouraRingManager.profileStore.weightKg,
                        ageYears: ouraRingManager.profileStore.ageYears
                    )
                } label: {
                    HStack {
                        Label(hk.isExporting ? "Exportiere…" : "Jetzt nach Apple Health exportieren", systemImage: "heart.text.square.fill")
                        Spacer()
                        if hk.isExporting {
                            ProgressView()
                        }
                    }
                }
                .disabled(hk.isExporting || healthStore.dailySummaries.isEmpty)
            }

            if let status = hk.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    // MARK: - 6. Synced Profile Info

    private var profileInfoSection: some View {
        Section(
            header: Text("Kalibrierung (automatisch aus PeakLog)"),
            footer: Text("Körpergewicht und Alter werden automatisch aus deinem PeakLog-Gewichtsverlauf und den Ernährungszielen übernommen.")
        ) {
            HStack {
                Text("Gewicht")
                Spacer()
                Text("\(Formatters.weight(ouraRingManager.profileStore.weightKg)) kg")
                    .foregroundColor(.secondary)
            }
            HStack {
                Text("Alter")
                Spacer()
                Text("\(ouraRingManager.profileStore.ageYears) Jahre")
                    .foregroundColor(.secondary)
            }
            Stepper(
                value: Binding(
                    get: { ouraRingManager.profileStore.sleepGoalHours },
                    set: { ouraRingManager.profileStore.sleepGoalHours = $0 }
                ),
                in: 5.0...10.5,
                step: 0.25
            ) {
                HStack {
                    Text("Schlafziel")
                    Spacer()
                    Text(String(format: "%.2f Std.", ouraRingManager.profileStore.sleepGoalHours))
                        .foregroundColor(.secondary)
                }
            }
        }
    }
}

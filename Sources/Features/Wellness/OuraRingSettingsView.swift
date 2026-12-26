import CoreBluetooth
import OuraRingCore
import SwiftUI
import UniformTypeIdentifiers

/// Local Oura Ring Gen3 settings: BLE pairing, Auth-Key, battery-friendly sync,
/// lossless `.obcbin`/JSON backup migration from OuraBLEConsole, and opt-in Apple Health export.
struct OuraRingSettingsView: View {
    @EnvironmentObject private var ouraRingManager: OuraRingManager

    var body: some View {
        OuraRingSettingsContent(
            ouraRingManager: ouraRingManager,
            ble: ouraRingManager.bleManager,
            hk: ouraRingManager.healthKitManager,
            healthStore: ouraRingManager.healthStore,
            registry: ouraRingManager.ringRegistry,
            profileStore: ouraRingManager.profileStore
        )
    }
}

private struct OuraRingSettingsContent: View {
    @ObservedObject var ouraRingManager: OuraRingManager
    @ObservedObject var ble: OuraBLEManager
    @ObservedObject var hk: HealthKitManager
    @ObservedObject var healthStore: HealthStore
    @ObservedObject var registry: RingRegistryStore
    @ObservedObject var profileStore: UserProfileStore

    @State private var isShowingImporter: Bool = false
    @State private var importFeedback: String? = nil
    @State private var importError: String? = nil
    @State private var exportedDiagnosticZipURL: URL? = nil
    @State private var exportedCompactZipURL: URL? = nil
    @State private var exportedJSONURL: URL? = nil
    @State private var showResetCursorConfirm: Bool = false
    @State private var ringToResetCursor: KnownRingProfile? = nil
    @State private var showBLELog: Bool = false

    private var isConnectingOrDiscovering: Bool {
        ble.connectionState == .connecting || ble.connectionState == .discovering
    }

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
            bleLogSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Oura Ring Einstellungen")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $isShowingImporter,
            allowedContentTypes: [.json, .zip, .data],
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
                ble.resetSyncCursor(for: ring)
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
            footer: Text("Bluetooth-Status: \(ble.bluetoothStateDescription). PeakLog nutzt kein dauerhaftes Hintergrund-BLE – die Verbindung wird nach jedem Sync automatisch getrennt. Falls das Verbinden hängt, stelle sicher, dass OuraBLEConsole oder die offizielle Oura-App nicht parallel verbunden sind.")
        ) {
            HStack(spacing: 10) {
                if isConnectingOrDiscovering || ble.isSyncing {
                    ProgressView()
                } else {
                    Image(systemName: ble.connectionState == .connected ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                        .foregroundColor(ble.connectionState == .connected ? .green : .secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(ble.connectionState.label)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(ble.connectionState == .connected ? .green : .primary)
                    if let status = ble.syncStatusText, !status.isEmpty {
                        Text(status)
                            .font(.caption2)
                            .foregroundColor(ble.isSyncing ? .blue : .orange)
                    } else if ble.connectionState == .connected {
                        Text("Auth: \(ble.authState.label)" + (ble.isNotifying ? " · Notify aktiv" : " · Notify startet…"))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                if let battery = ouraRingManager.latestBatteryPercent {
                    Text("\(battery)% Akku")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            if ble.connectionState == .connected {
                Button {
                    ouraRingManager.syncNow()
                } label: {
                    HStack {
                        Label(
                            ble.isSyncing ? (ble.syncStatusText ?? "Synchronisiere…") : "Jetzt synchronisieren",
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                        Spacer()
                        if ble.isSyncing {
                            ProgressView()
                        }
                    }
                }
                .disabled(ble.isSyncing || !ble.isAuthKeyValid)

                Button(role: .destructive) {
                    ble.disconnect()
                } label: {
                    Label("Verbindung trennen", systemImage: "xmark.circle")
                }
            } else if isConnectingOrDiscovering {
                Button(role: .destructive) {
                    ble.disconnect()
                } label: {
                    Label("Verbinden abbrechen", systemImage: "xmark.circle")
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

            if !ble.discoveredPeripherals.isEmpty && ble.connectionState != .connected {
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
                                Text(String(device.id.uuidString.prefix(8))
                                     + (device.isSystemConnected ? " · iOS-verbunden" : "")
                                     + (device.rssi.map { " · \($0) dBm" } ?? ""))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if isConnectingOrDiscovering && ble.connectedRingId == device.id.uuidString {
                                ProgressView()
                            } else {
                                Text("Verbinden")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                    .disabled(isConnectingOrDiscovering)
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

                        if ble.connectionState == .disconnected {
                            Button("Verbinden") {
                                ble.connectToKnownRing(ring)
                            }
                            .font(.caption2)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }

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
            footer: Text("Hinweis: Beim Backup-Import aus OuraBLEConsole wird der Auth-Key aus Sicherheitsgründen nicht mitexportiert. Trage deinen 16-Byte-Hex-Key (32 Zeichen) hier einmalig ein – danach authentifiziert und synchronisiert der Ring automatisch.")
        ) {
            SecureField("32 Hex-Zeichen (16 Bytes)", text: $ble.authKeyHex)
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
                    .foregroundColor(ble.authState == .authenticated ? .green : .secondary)
            }

            if let failure = ble.authState.failureReason {
                Text(failure)
                    .font(.caption2)
                    .foregroundColor(.red)
            }

            if ble.connectionState == .connected && ble.isAuthKeyValid {
                if ble.authState != .authenticated {
                    Button {
                        ble.authenticate(fetchBatteryOnSuccess: true)
                    } label: {
                        Label("Jetzt authentifizieren", systemImage: "lock.open.fill")
                    }
                }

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
            footer: Text("Im Akku-Schonmodus trennt PeakLog die BLE-Verbindung 1,5 Sekunden nach jedem Sync automatisch. Auto-Sync startet maximal alle 30 Minuten beim Öffnen der App. Bei aktivem geteiltem Speicher reicht 1× Synchronisieren für PeakLog und OuraBLEConsole gemeinsam.")
        ) {
            HStack {
                Text("Geteilter Speicher (OuraBLEConsole)")
                Spacer()
                Text(ouraRingManager.isSharedAppGroupActive ? "Aktiv (App Group)" : "Lokal (Fallback)")
                    .font(.subheadline)
                    .foregroundColor(ouraRingManager.isSharedAppGroupActive ? .green : .secondary)
            }
            Toggle("Auto-Sync beim App-Start (30 Min.)", isOn: $ouraRingManager.autoSyncOnLaunchEnabled)
            Toggle("Akku-Schonmodus (Auto-Disconnect)", isOn: $ble.powerSaverDisconnectAfterSync)
        }
    }

    // MARK: - 4. Backup & Migration

    private var backupMigrationSection: some View {
        Section(
            header: Text("Datenübernahme & Analyse-Export"),
            footer: Text("Gespeichert: \(healthStore.rawEvents.count) Roh-Events (\(ByteCountFormatter.string(fromByteCount: healthStore.rawEventsFileSizeBytes, countStyle: .file))) · \(healthStore.dailySummaries.count) Tage. Der 7-Tage-Diagnose-Export (~2–3 MB) enthält alle Rohdaten der letzten 7 Tage inkl. Zeit-Ankern fertig als .zip. Unterstützt .zip, .obcbin und JSON beim Import.")
        ) {
            Button {
                exportedDiagnosticZipURL = ouraRingManager.exportDiagnosticZip(days: 7)
            } label: {
                Label("Diagnose-Export vorbereiten (Letzte 7 Tage, .zip)", systemImage: "stethoscope")
            }

            if let diagURL = exportedDiagnosticZipURL {
                ShareLink(item: diagURL) {
                    Label(
                        "7-Tage-Diagnose teilen (\(formattedFileSize(for: diagURL)))",
                        systemImage: "square.and.arrow.up"
                    )
                    .foregroundColor(.green)
                }
            }

            Button {
                exportedCompactZipURL = ouraRingManager.exportCompactBackupZip()
            } label: {
                Label("Kompaktes Voll-Backup vorbereiten (.zip)", systemImage: "archivebox.fill")
            }

            if let zipURL = exportedCompactZipURL {
                ShareLink(item: zipURL) {
                    Label(
                        "Voll-Backup teilen (\(formattedFileSize(for: zipURL)))",
                        systemImage: "square.and.arrow.up"
                    )
                    .foregroundColor(.green)
                }
            }

            Button {
                isShowingImporter = true
            } label: {
                Label("Oura Backup importieren (.zip / .obcbin / .json)", systemImage: "square.and.arrow.down")
            }

            Button {
                exportedJSONURL = ouraRingManager.exportBackupJSON()
            } label: {
                Label("Legacy JSON-Backup vorbereiten", systemImage: "doc.badge.arrow.up")
            }

            if let jsonURL = exportedJSONURL {
                ShareLink(item: jsonURL) {
                    Label(
                        "JSON-Backup teilen (\(formattedFileSize(for: jsonURL)))",
                        systemImage: "square.and.arrow.up"
                    )
                    .foregroundColor(.green)
                }
            }
        }
    }

    private func formattedFileSize(for url: URL) -> String {
        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard bytes > 0 else { return url.lastPathComponent }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    // MARK: - 5. Apple Health Export (Cross-Source Protected)

    private var appleHealthExportSection: some View {
        Section(
            header: Text("Apple Health Export (Oura-Daten)"),
            footer: Text("Alle Kategorien sind standardmäßig AUS. PeakLog prüft vor jedem Schreiben alle Apple-Health-Quellen auf bestehende oura_*-IDs (inkl. früherer OuraBLEConsole-Exporte), um Duplikate zuverlässig zu verhindern. Deaktiviere den Health-Export in OuraBLEConsole, wenn PeakLog schreibt.")
        ) {
            Toggle("Schlafphasen exportieren", isOn: $hk.exportSleep)
            Toggle("Herzfrequenz exportieren", isOn: $hk.exportHeartRate)
            Toggle("Ruhepuls exportieren", isOn: $hk.exportRestingHeartRate)
            Toggle("Schritte exportieren", isOn: $hk.exportSteps)
            Toggle("Aktiv-Kalorien exportieren", isOn: $hk.exportActiveCalories)
            Toggle("SpO2 exportieren", isOn: $hk.exportSpO2)

            if hk.isAnyCategoryEnabled {
                Button {
                    hk.exportSummaries(
                        healthStore.dailySummaries,
                        weightKg: profileStore.weightKg,
                        ageYears: profileStore.ageYears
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
                Text("\(Formatters.weight(profileStore.weightKg)) kg")
                    .foregroundColor(.secondary)
            }
            HStack {
                Text("Alter")
                Spacer()
                Text("\(profileStore.ageYears) Jahre")
                    .foregroundColor(.secondary)
            }
            Stepper(
                value: $profileStore.sleepGoalHours,
                in: 5.0...10.5,
                step: 0.25
            ) {
                HStack {
                    Text("Schlafziel")
                    Spacer()
                    Text(String(format: "%.2f Std.", profileStore.sleepGoalHours))
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    // MARK: - 7. Compact BLE Diagnostic Log

    private var bleLogSection: some View {
        Section {
            DisclosureGroup("BLE-Diagnose-Log (\(ble.logs.count))", isExpanded: $showBLELog) {
                let recent = Array(ble.logs.suffix(12).reversed())
                if recent.isEmpty {
                    Text("Noch keine BLE-Einträge.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(recent) { entry in
                        Text(entry.formattedLine)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(entry.direction == .err ? .red : .secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .font(.caption)
        }
    }
}

import OuraRingCore
import SwiftUI

/// Compact, calm recovery & readiness overview card placed on PeakLog's Start tab.
/// Tapping drills down into `OuraRecoveryHubView`.
struct OuraRecoveryCardView: View {
    @EnvironmentObject private var ouraRingManager: OuraRingManager
    var onOpenRecoveryTab: (() -> Void)? = nil

    private var latest: DailyHealthSummary? {
        ouraRingManager.latestSummary
    }

    private var syncSubtitle: String {
        if ouraRingManager.bleManager.isSyncing {
            return ouraRingManager.bleManager.syncStatusText ?? "Synchronisiere Ring…"
        }
        if ouraRingManager.healthStore.isLoadingFromDisk {
            return "Lade lokale Ringdaten…"
        }
        var parts: [String] = []
        if let synced = ouraRingManager.healthStore.lastSyncDate {
            parts.append(Self.shortSyncTime(synced))
        }
        if let battery = ouraRingManager.latestBatteryPercent {
            parts.append("\(battery)% Akku")
        }
        if parts.isEmpty {
            return latest != nil ? "Lokal gespeichert" : "Oura Ring lokal (BLE)"
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func openHubTrigger<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        if let onOpenRecoveryTab {
            Button(action: onOpenRecoveryTab, label: label)
                .buttonStyle(.plain)
        } else {
            NavigationLink {
                OuraRecoveryHubView()
            } label: {
                label()
            }
            .buttonStyle(.plain)
        }
    }

    var body: some View {
        if !ouraRingManager.hasAnyRingOrData {
            openHubTrigger {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.cyan.opacity(0.14))
                            .frame(width: 38, height: 38)
                        Image(systemName: "circle.circle.fill")
                            .font(.title3)
                            .foregroundColor(.cyan)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Erholung & Oura Ring")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                        Text("Ring per BLE verbinden oder OuraBLEConsole-Daten importieren")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .strongCard(padding: 12)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    openHubTrigger {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.heart.fill")
                                .foregroundColor(.teal)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Erholung & Oura")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.primary)
                                Text(syncSubtitle)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer()

                    if ouraRingManager.bleManager.hasSavedPeripheral && ouraRingManager.bleManager.isAuthKeyValid {
                        Button {
                            ouraRingManager.syncNow()
                        } label: {
                            Group {
                                if ouraRingManager.bleManager.isSyncing {
                                    ProgressView()
                                        .scaleEffect(0.75)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                }
                            }
                            .frame(width: 28, height: 28)
                            .background(Color.teal.opacity(0.14))
                            .foregroundColor(.teal)
                            .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(ouraRingManager.bleManager.isSyncing || ouraRingManager.healthStore.isLoadingFromDisk)
                        .accessibilityLabel("Oura Ring synchronisieren")
                    }

                    openHubTrigger {
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                openHubTrigger {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            compactTile(
                                value: latest?.readinessScore.map { "\($0)" } ?? "–",
                                label: "Readiness",
                                color: readinessColor(latest?.readinessScore)
                            )
                            compactTile(
                                value: latest?.formattedSleepDuration ?? "–",
                                label: "Schlaf",
                                color: .indigo
                            )
                            compactTile(
                                value: latest?.averageHRVms.map { "\(Int($0.rounded())) ms" } ?? "–",
                                label: "HRV",
                                color: .purple
                            )
                            compactTile(
                                value: latest?.measuredSteps.map { Self.formattedSteps($0) } ?? "–",
                                label: "Schritte",
                                color: .blue
                            )
                        }

                        if !ouraRingManager.pendingWalkProposals.isEmpty {
                            let count = ouraRingManager.pendingWalkProposals.count
                            HStack(spacing: 6) {
                                Image(systemName: "figure.walk")
                                    .font(.caption2)
                                Text(count == 1
                                     ? "1 erkannter Spaziergang zum Prüfen"
                                     : "\(count) erkannte Spaziergänge zum Prüfen")
                                    .font(.caption2)
                                    .fontWeight(.semibold)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.green.opacity(0.12))
                            .foregroundColor(.green)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .strongCard(padding: 12)
        }
    }

    private func compactTile(value: String, label: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundColor(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(color.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func readinessColor(_ score: Int?) -> Color {
        guard let score else { return .teal }
        if score >= 80 { return .green }
        if score >= 65 { return .orange }
        return .red
    }

    private static func formattedSteps(_ steps: Int) -> String {
        if steps >= 1000 {
            let k = Double(steps) / 1000.0
            return String(format: "%.1fk", k).replacingOccurrences(of: ".", with: ",")
        }
        return "\(steps)"
    }

    private static func shortSyncTime(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "de_DE")
            f.dateFormat = "'Heute,' HH:mm"
            return f.string(from: date)
        }
        return Formatters.shortDate(date)
    }
}

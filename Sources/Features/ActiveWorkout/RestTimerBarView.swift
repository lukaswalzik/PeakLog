import SwiftUI
import UIKit

struct RestTimerBarView: View {
    @ObservedObject var timerManager: RestTimerManager

    private let quickPresets: [(label: String, seconds: Int)] = [
        ("60s", 60),
        ("90s", 90),
        ("2m", 120),
        ("3m", 180)
    ]

    private var formattedCountdown: String {
        let mins = timerManager.remainingSeconds / 60
        let secs = timerManager.remainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    var body: some View {
        VStack(spacing: 0) {
            if timerManager.isRunning {
                ProgressView(value: timerManager.progress)
                    .progressViewStyle(.linear)
                    .tint(.accentColor)

                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "timer")
                            .font(.headline)
                            .foregroundColor(.accentColor)

                        Text(formattedCountdown)
                            .font(.title3)
                            .fontWeight(.bold)
                            .monospacedDigit()
                    }

                    Spacer()

                    Button("-15s") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        timerManager.adjust(by: -15)
                    }
                    .font(.caption)
                    .fontWeight(.semibold)
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("+30s") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        timerManager.adjust(by: 30)
                    }
                    .font(.caption)
                    .fontWeight(.semibold)
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Überspringen") {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        timerManager.skip()
                    }
                    .font(.caption)
                    .fontWeight(.semibold)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            } else {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Image(systemName: "timer")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text("Pause:")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                    }

                    ForEach(quickPresets, id: \.seconds) { preset in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            timerManager.start(seconds: preset.seconds)
                        } label: {
                            Text(preset.label)
                                .font(.caption)
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Color(uiColor: .tertiarySystemFill))
                                .foregroundColor(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
        .background(.regularMaterial)
        .overlay(
            Divider(),
            alignment: .top
        )
    }
}

struct RestTimerBarView_Previews: PreviewProvider {
    static var previews: some View {
        let manager = RestTimerManager()
        RestTimerBarView(timerManager: manager)
    }
}

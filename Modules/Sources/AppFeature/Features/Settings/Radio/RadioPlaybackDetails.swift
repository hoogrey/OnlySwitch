import RadioBrowser
import SwiftUI

/// Both the settings page and the two Radio tabs observe the same host deadline.
struct RadioPlaybackDetails: View {
    let playback: RadioPlaybackStatus
    let send: (RadioTimerRequest) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                information.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                timer
            }
            VStack(alignment: .leading, spacing: 6) {
                information
                timer
            }
        }
        .font(.caption)
    }

    private var information: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(playback.connectionText)
                .accessibilityAddTraits(.updatesFrequently)
            if playback.isPlaying {
                Text(playback.audioDetails)
            }
        }
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var timer: some View {
        HStack(spacing: 6) {
            if let deadline = playback.stopDeadline {
                Text(timerInterval: min(.now, deadline)...deadline, countsDown: true)
                    .monospacedDigit()
                    .fixedSize()
                    .accessibilityAddTraits(.updatesFrequently)
                Button(RadioStrings.text("Radio Cancel Timer"), systemImage: "xmark.circle.fill") {
                    send(.cancel(deadline: deadline))
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help(RadioStrings.text("Radio Cancel Timer"))
            }
            if playback.isPlaying, let sessionID = playback.sessionID {
                Menu {
                    ForEach(RadioTimerRequest.presets, id: \.self) { minutes in
                        Button(RadioStrings.timerDuration(minutes)) {
                            send(.set(minutes: minutes, sessionID: sessionID))
                        }
                    }
                } label: {
                    Label(RadioStrings.text("Radio Sleep Timer"), systemImage: "timer")
                }
                .controlSize(.small)
                .fixedSize()
            }
        }
    }
}

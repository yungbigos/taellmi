import SwiftUI

/// A spoken thought whose words are still being transcribed. Shows what the live preview heard, in quiet ink so it
/// reads as provisional, or soft lines where the words will be; under it a moving waveform and "transcribing …".
/// The real text replaces all of it on its own. Nothing here is saved.
struct TranscribingPlaceholder: View {
    /// What the live preview heard while you spoke; nil after a relaunch or when it heard nothing.
    let heard: String?
    @Environment(\.brand) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: brand.space(.xs)) {
            if let heard, !heard.isEmpty {
                Text(heard)
                    .brandFont("text.thought")
                    .brandForeground(.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // Only the shape of words: the system draws these as soft bars.
                Text(Self.lines)
                    .brandFont("text.thought")
                    .brandForeground(.quiet)
                    .redacted(reason: .placeholder)
                    .accessibilityHidden(true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            TranscribingLabel()
        }
        .brandAnimation(\.crossfade, value: heard)
    }

    /// Filler that is never shown as text, only as the outline of two lines.
    private static let lines =
        "words follow here once the recording is written down, a line or two\nand a little more"
}

/// "transcribing …" with a waveform that moves while the words are on their way; still under Reduce Motion.
struct TranscribingLabel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.brand) private var brand

    var body: some View {
        HStack(spacing: brand.space(.xs)) {
            Image(systemName: "waveform")
                .symbolEffect(.variableColor.iterative, options: .repeat(.continuous), isActive: !reduceMotion)
                .accessibilityHidden(true)
            Text(ThoughtMeta.transcribing)
        }
        .brandFont("text.label")
        .brandForeground(.quiet)
        .accessibilityElement(children: .combine)
    }
}

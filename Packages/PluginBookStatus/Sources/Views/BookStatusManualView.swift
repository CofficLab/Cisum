import LumiUI
import SwiftUI

/// 有声书状态 说明书 —— 章节式文档。
struct BookStatusManualView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ManualHeader(title: String(localized: "Book Status", bundle: .module), subtitle: String(localized: "User Manual", bundle: .module))

            ManualSectionHeader(number: 1, title: String(localized: "Overview", bundle: .module))
            Text("Shows the continue-listening card and the iCloud loading banner above the player controls for audiobooks.", bundle: .module)
                .font(.appBody)
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)

            ManualSectionHeader(number: 2, title: String(localized: "Core Capabilities", bundle: .module))
            ManualBulletList(items: [
                .init(String(localized: "Continue listening: shows the last audiobook, chapter and position, and resumes with one tap.", bundle: .module)),
                .init(String(localized: "Named loading: shows which chapter is being fetched and how far it has gone.", bundle: .module)),
                .init(String(localized: "Cancel: stops waiting without treating it as a failure.", bundle: .module)),
                .init(String(localized: "Retry: re-runs the last failed load from the same start time.", bundle: .module)),
                .init(String(localized: "Plain-language failures: the engine detail stays in the tooltip and accessibility hint.", bundle: .module)),
            ])

            ManualSectionHeader(number: 3, title: String(localized: "Basic Operations", bundle: .module))
            ManualStepList(items: [
                .init(String(localized: "Tap an audiobook tile to start loading its chapter.", bundle: .module)),
                .init(String(localized: "Tap the play button on the continue-listening card to resume where you left off.", bundle: .module)),
                .init(String(localized: "While it loads, tap Cancel to stop waiting.", bundle: .module)),
                .init(String(localized: "If loading fails, tap Retry to run it again.", bundle: .module)),
            ])

            ManualSectionHeader(number: 4, title: String(localized: "Notes", bundle: .module))
            ManualBulletList(items: [
                .init(String(localized: "Both the banner and the card only appear in the audiobooks scene.", bundle: .module)),
                .init(String(localized: "The loading banner takes priority over the continue-listening card.", bundle: .module)),
                .init(String(localized: "The continue-listening card hides while audio is playing so the progress bar stays available.", bundle: .module)),
                .init(String(localized: "Cancelling keeps the iCloud transfer running in the background.", bundle: .module)),
                .init(String(localized: "The slot replaces the state and progress rows so the control area never changes height.", bundle: .module)),
            ])
        }
        .frame(maxWidth: 620, alignment: .leading)
    }
}

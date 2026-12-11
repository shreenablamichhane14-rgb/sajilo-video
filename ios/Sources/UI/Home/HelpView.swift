import SwiftUI

/// "How to make a video" in five steps, and the About part with the credits of the built-in music.
struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    private var steps: [HelpStep] {
        [
            HelpStep(id: 1, icon: "video.fill",
                     text: T("Press \"Record a video\" to film something new, or \"Choose from Photos\" to use videos and photos you already have.",
                             "नयाँ भिडियो खिच्न \"भिडियो खिच्नुहोस्\" थिच्नुहोस्, वा पहिले नै भएका भिडियो र फोटो लिन \"ग्यालरीबाट छान्नुहोस्\" थिच्नुहोस्।")),
            HelpStep(id: 2, icon: "sparkles",
                     text: T("The app asks what the video is for. Press one picture, for example Birthday, and the phone makes the video for you.",
                             "एपले यो भिडियो केको लागि हो भनेर सोध्छ। एउटा चित्र थिच्नुहोस्, जस्तै जन्मदिन, अनि फोनले आफैं भिडियो बनाइदिन्छ।")),
            HelpStep(id: 3, icon: "wand.and.stars",
                     text: T("Under your video there is a row of buttons. Press one to make the video shorter, write on it, or put a song on it.",
                             "भिडियोको तल बटनहरूको लहर छ। भिडियो छोटो बनाउन, अक्षर लेख्न वा गीत राख्न कुनै एउटा थिच्नुहोस्।")),
            HelpStep(id: 4, icon: "play.fill",
                     text: T("Press the play button to watch it. If you do not like a change, press the Undo button at the top.",
                             "हेर्नको लागि \"चलाउनुहोस्\" बटन थिच्नुहोस्। कुनै कुरा मन परेन भने माथिको \"फिर्ता\" बटन थिच्नुहोस्।")),
            HelpStep(id: 5, icon: "square.and.arrow.down",
                     text: T("When you like it, press the green \"Save video\" button. Your video goes into Photos.",
                             "मन परेपछि हरियो \"भिडियो सेभ गर्नुहोस्\" बटन थिच्नुहोस्। भिडियो तपाईंको ग्यालरीमा बस्छ।")),
            HelpStep(id: 6, icon: "square.and.arrow.up",
                     text: T("Then press \"Share\" to send it to your family.",
                             "त्यसपछि परिवारलाई दिन \"पठाउनुहोस्\" थिच्नुहोस्।"))
        ]
    }

    private var versionText: String {
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
        return T("Version", "संस्करण") + " " + version
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(T("How to make a video", "भिडियो कसरी बनाउने"))
                            .font(Theme.titleFont)
                            .foregroundColor(Theme.text)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true)

                        ForEach(steps) { step in
                            HelpStepRow(step: step)
                        }

                        Text(T("Do not worry. Nothing you press can spoil your own videos and photos.",
                               "नडराउनुहोस्। जे थिचे पनि तपाईंका आफ्नै भिडियो र फोटो बिग्रँदैनन्।"))
                            .font(Theme.bodyFont)
                            .foregroundColor(Theme.accent)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 4)

                        about
                    }
                    .padding(.horizontal, Theme.pad)
                    .padding(.top, 24)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)

                BigButton(T("Close", "बन्द गर्नुहोस्"), icon: "xmark", kind: .primary, id: "help.close") {
                    dismiss()
                }
                .padding(.horizontal, Theme.pad)
                .padding(.top, 12)
                .padding(.bottom, 12)
            }
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("About", "यो एपको बारेमा"))
                .font(Theme.headFont)
                .foregroundColor(Theme.text)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 4) {
                Text(T("Sajilo Video", "सजिलो भिडियो"))
                    .font(Theme.bodyFont)
                    .foregroundColor(Theme.text)
                Text(versionText)
                    .font(Theme.smallFont)
                    .foregroundColor(Theme.textDim)
            }
            .padding(Theme.pad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()

            Text(T("The music in this app", "यो एपका गीतहरू"))
                .font(Theme.bodyFont.weight(.semibold))
                .foregroundColor(Theme.text)
                .padding(.top, 4)

            ForEach(BuiltInMusic.all) { tune in
                HelpCreditRow(symbol: nil, title: T(tune.titleEN, tune.titleNE), credit: tune.credit)
            }
            HelpCreditRow(symbol: nil, title: T("More music (the songs you get inside the app)", "थप गीतहरू (एपभित्रबाट लिइएका)"),
                          credit: "Music by Kevin MacLeod (incompetech.com). Licensed under Creative Commons Attribution 4.0.")

            if !BuiltInSounds.all.isEmpty {
                Text(T("The fun sounds in this app", "यो एपका रमाइला आवाजहरू"))
                    .font(Theme.bodyFont.weight(.semibold))
                    .foregroundColor(Theme.text)
                    .padding(.top, 4)

                ForEach(BuiltInSounds.all) { sound in
                    HelpCreditRow(symbol: sound.symbol, title: T(sound.titleEN, sound.titleNE), credit: sound.credit)
                }
            }
        }
    }
}

private struct HelpStep: Identifiable {
    let id: Int
    let icon: String
    let text: String
}

/// One numbered step: the number, a big icon, and one or two plain sentences.
private struct HelpStepRow: View {
    let step: HelpStep

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 8) {
                Text(String(step.id))
                    .font(Theme.titleFont)
                    .foregroundColor(Theme.accent)
                Image(systemName: step.icon)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(Theme.onAccent)
                    .frame(width: 60, height: 60)
                    .background(Theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .frame(width: 60)
            Text(step.text)
                .font(Theme.bodyFont)
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

/// The name of a tune or sound and who made it. The licence asks for this line.
private struct HelpCreditRow: View {
    let symbol: String?
    let title: String
    let credit: String

    private var heading: String {
        if let symbol, !symbol.isEmpty {
            return symbol + " " + title
        }
        return title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(heading)
                .font(Theme.bodyFont)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if !credit.isEmpty {
                Text(credit)
                    .font(Theme.smallFont)
                    .foregroundColor(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.pad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

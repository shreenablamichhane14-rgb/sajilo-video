import SwiftUI

// The very first page, shown once: which language does she read? Two very large buttons, one press,
// and the page never comes again (AppSettings.needsWelcome). The language can still be changed later
// with the language button on the home page.
//
// This is the one page whose words do NOT go through T(english, nepali): no language is chosen yet,
// so both are shown together, each written in its own script.

struct WelcomeView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            GeometryReader { geo in
                // The page fits every phone. It scrolls only when the screen is very small (a small
                // phone with the display zoomed), so that both buttons can always be reached.
                ScrollView(.vertical) {
                    page
                        .padding(.horizontal, Theme.pad)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var page: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 12)
            Text(verbatim: "🙏")
                .font(.system(size: 64))
                .accessibilityHidden(true)
            Text(verbatim: "नमस्ते")
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .foregroundColor(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(verbatim: "कुन भाषामा चलाउने?")
                .font(Theme.headFont)
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "Which language do you want?")
                .font(Theme.bodyFont)
                .foregroundColor(Theme.textDim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: {
                Haptics.tap()
                settings.choose(.nepali)
            }) {
                HomeBigLabel(title: "नेपाली", icon: "globe", fill: Theme.accent, ink: Theme.onAccent)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityIdentifier("welcome.nepali")
            .padding(.top, 12)
            Button(action: {
                Haptics.tap()
                settings.choose(.english)
            }) {
                HomeBigLabel(title: "English", icon: "globe", fill: Theme.text, ink: Theme.onAccent)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityIdentifier("welcome.english")
            Text(verbatim: "पछि पनि फेर्न सकिन्छ।\nYou can change it later.")
                .font(Theme.smallFont)
                .foregroundColor(Theme.textDim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
        }
    }
}

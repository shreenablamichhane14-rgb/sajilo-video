import Foundation

/// The tunes that ship inside the app. Made by tools/make_media.sh (see CREDITS.md for licences).
/// Each file is the first 70 seconds of the track, faded out and set to about -16 LUFS.
enum BuiltInMusicCatalog {
    static let tunes: [BuiltInTune] = [
        BuiltInTune(id: "happy", titleEN: "Happy morning", titleNE: "रमाइलो बिहान",
                    resource: "tune_happy.m4a", duration: 70,
                    credit: "\"Carefree\" by Kevin MacLeod (incompetech.com), shortened. Licensed under Creative Commons Attribution 4.0."),
        BuiltInTune(id: "calm", titleEN: "Calm and gentle", titleNE: "शान्त धुन",
                    resource: "tune_calm.m4a", duration: 70,
                    credit: "\"Dreamy Flashback\" by Kevin MacLeod (incompetech.com), shortened. Licensed under Creative Commons Attribution 4.0."),
        BuiltInTune(id: "warm", titleEN: "Warm memories", titleNE: "मीठो सम्झना",
                    resource: "tune_warm.m4a", duration: 70,
                    credit: "\"Heartwarming\" by Kevin MacLeod (incompetech.com), shortened. Licensed under Creative Commons Attribution 4.0."),
        BuiltInTune(id: "festive", titleEN: "Celebration", titleNE: "चाडपर्वको खुशी",
                    resource: "tune_festive.m4a", duration: 70,
                    credit: "\"Life of Riley\" by Kevin MacLeod (incompetech.com), shortened. Licensed under Creative Commons Attribution 4.0."),
        BuiltInTune(id: "raga", titleEN: "Sitar and tabla", titleNE: "सितार र तबला",
                    resource: "tune_raga.m4a", duration: 70,
                    credit: "\"Jalandhar\" by Kevin MacLeod (incompetech.com), shortened. Licensed under Creative Commons Attribution 4.0."),
    ]
}

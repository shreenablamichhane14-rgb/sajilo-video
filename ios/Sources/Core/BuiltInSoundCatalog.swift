import Foundation

/// The fun sounds that ship inside the app. Written by the assets step (see CREDITS.md for licences).
enum BuiltInSoundCatalog {
    static let sounds: [BuiltInSound] = [
        BuiltInSound(id: "applause", titleEN: "Applause", titleNE: "ताली", symbol: "👏", resource: "sfx_applause.m4a", duration: 4.6, credit: "\"applause-2\" by Sandermotions, Wikimedia Commons, CC0"),
        BuiltInSound(id: "tada", titleEN: "Ta-da!", titleNE: "बधाई धुन", symbol: "🎉", resource: "sfx_tada.m4a", duration: 1.7, credit: "Made for this app"),
        BuiltInSound(id: "laughter", titleEN: "Laughter", titleNE: "हाँसो", symbol: "😂", resource: "sfx_laughter.m4a", duration: 0.95, credit: "\"Short clip of girl laughing\" by lmbubec, Wikimedia Commons, CC0"),
        BuiltInSound(id: "whoosh", titleEN: "Whoosh", titleNE: "हावाको सुइँय", symbol: "💨", resource: "sfx_whoosh.m4a", duration: 0.7, credit: "Made for this app"),
        BuiltInSound(id: "pop", titleEN: "Pop", titleNE: "पट्ट", symbol: "🎈", resource: "sfx_pop.m4a", duration: 0.2, credit: "Made for this app"),
        BuiltInSound(id: "sparkle", titleEN: "Magic sparkle", titleNE: "जादुको झिलिमिली", symbol: "✨", resource: "sfx_sparkle.m4a", duration: 1.7, credit: "Made for this app"),
        BuiltInSound(id: "bell", titleEN: "Temple bell", titleNE: "मन्दिरको घण्टी", symbol: "🔔", resource: "sfx_bell.m4a", duration: 4.6, credit: "Made for this app"),
        BuiltInSound(id: "gong", titleEN: "Big gong", titleNE: "ठूलो घण्ट", symbol: "🛕", resource: "sfx_gong.m4a", duration: 5.3, credit: "\"Gong or bell vibrant (short)\" from PDSounds, Wikimedia Commons, CC0"),
        BuiltInSound(id: "drumroll", titleEN: "Drum roll", titleNE: "ढोल", symbol: "🥁", resource: "sfx_drumroll.m4a", duration: 3.98, credit: "\"Drum Roll Intro\" by Iwan Sounds and DIY, Wikimedia Commons, CC0"),
        BuiltInSound(id: "camera", titleEN: "Camera click", titleNE: "क्यामेराको क्लिक", symbol: "📸", resource: "sfx_camera.m4a", duration: 0.31, credit: "SLR shutter recording by Smial, Wikimedia Commons, CC0"),
        BuiltInSound(id: "kiss", titleEN: "Kiss", titleNE: "म्वाइँ", symbol: "😘", resource: "sfx_kiss.m4a", duration: 0.33, credit: "Made for this app"),
        BuiltInSound(id: "birds", titleEN: "Bird song", titleNE: "चराको आवाज", symbol: "🐦", resource: "sfx_birds.m4a", duration: 3.3, credit: "\"Black-capped Chickadee 201947598\" by ngoomie, Wikimedia Commons, CC0"),
        BuiltInSound(id: "boing", titleEN: "Boing", titleNE: "उफ्रेको आवाज", symbol: "🐸", resource: "sfx_boing.m4a", duration: 0.95, credit: "Made for this app"),
        BuiltInSound(id: "bikebell", titleEN: "Bicycle bell", titleNE: "साइकलको घण्टी", symbol: "🚲", resource: "sfx_bikebell.m4a", duration: 1.3, credit: "\"Bicycle-bell-1\" by Soundscape_Leuphana, Wikimedia Commons, CC0"),
        // Added in 1.6, synthesised by tools/make_sfx.py. Lengths as ffprobe reads them from the files.
        BuiltInSound(id: "ding", titleEN: "Right answer", titleNE: "सही जवाफ", symbol: "🛎️", resource: "sfx_ding.m4a", duration: 1.22, credit: "Made for this app"),
        BuiltInSound(id: "harp", titleEN: "Magic harp", titleNE: "जादुको वीणा", symbol: "🪄", resource: "sfx_harp.m4a", duration: 2.22, credit: "Made for this app"),
        BuiltInSound(id: "rimshot", titleEN: "Ba-dum-tss", titleNE: "ठट्टाको ढोल", symbol: "😜", resource: "sfx_rimshot.m4a", duration: 1.82, credit: "Made for this app"),
        BuiltInSound(id: "sadhorn", titleEN: "Sad trombone", titleNE: "उदास बाजा", symbol: "😢", resource: "sfx_sadhorn.m4a", duration: 2.62, credit: "Made for this app"),
        BuiltInSound(id: "fanfare", titleEN: "Trumpet call", titleNE: "तुरहीको धुन", symbol: "🎺", resource: "sfx_fanfare.m4a", duration: 2.02, credit: "Made for this app"),
        BuiltInSound(id: "heartbeat", titleEN: "Heartbeat", titleNE: "मुटुको ढुकढुकी", symbol: "💓", resource: "sfx_heartbeat.m4a", duration: 2.0, credit: "Made for this app"),
        BuiltInSound(id: "ticktock", titleEN: "Tick tock", titleNE: "घडीको टिकटिक", symbol: "🕰️", resource: "sfx_ticktock.m4a", duration: 2.0, credit: "Made for this app"),
        BuiltInSound(id: "slideup", titleEN: "Whistle up", titleNE: "माथि जाने सिट्टी", symbol: "🚀", resource: "sfx_slideup.m4a", duration: 0.87, credit: "Made for this app"),
        BuiltInSound(id: "slidedown", titleEN: "Whistle down", titleNE: "तल झर्ने सिट्टी", symbol: "🪂", resource: "sfx_slidedown.m4a", duration: 1.12, credit: "Made for this app"),
        BuiltInSound(id: "levelup", titleEN: "Well done!", titleNE: "स्याबास!", symbol: "🏆", resource: "sfx_levelup.m4a", duration: 1.52, credit: "Made for this app"),
    ]
}

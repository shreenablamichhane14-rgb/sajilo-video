# Credits

## Music

All five tunes are by Kevin MacLeod, published by the author at incompetech.com under the
Creative Commons Attribution 4.0 International licence (CC BY 4.0):
https://creativecommons.org/licenses/by/4.0/

Licence confirmed on the author's own pages on 2026-12-11:
https://incompetech.com/music/royalty-free/faq.html ("Licensed under Creative Commons: By Attribution 4.0")
and https://incompetech.com/music/royalty-free/licenses/ ("Creative Commons: Free. Requires that you credit the music.").

Changes made (CC BY asks that changes are stated): each file is the first 70 seconds of the track
with a 2 second fade out, loudness set to about -16 LUFS, encoded as AAC 96 kbps.

| File | Name in the app | Title | Author | Source | Licence |
|------|-----------------|-------|--------|--------|---------|
| `tune_happy.m4a` | Happy morning | Carefree | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Carefree.mp3 | CC BY 4.0 |
| `tune_calm.m4a` | Calm and gentle | Dreamy Flashback | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Dreamy%20Flashback.mp3 | CC BY 4.0 |
| `tune_warm.m4a` | Warm memories | Heartwarming | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Heartwarming.mp3 | CC BY 4.0 |
| `tune_festive.m4a` | Celebration | Life of Riley | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Life%20of%20Riley.mp3 | CC BY 4.0 |
| `tune_raga.m4a` | Sitar and tabla | Jalandhar | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Jalandhar.mp3 | CC BY 4.0 |

Credit lines in the form the author asks for:

- Carefree Kevin MacLeod (incompetech.com). Licensed under Creative Commons: By Attribution 4.0. https://creativecommons.org/licenses/by/4.0/
- Dreamy Flashback Kevin MacLeod (incompetech.com). Licensed under Creative Commons: By Attribution 4.0. https://creativecommons.org/licenses/by/4.0/
- Heartwarming Kevin MacLeod (incompetech.com). Licensed under Creative Commons: By Attribution 4.0. https://creativecommons.org/licenses/by/4.0/
- Life of Riley Kevin MacLeod (incompetech.com). Licensed under Creative Commons: By Attribution 4.0. https://creativecommons.org/licenses/by/4.0/
- Jalandhar Kevin MacLeod (incompetech.com). Licensed under Creative Commons: By Attribution 4.0. https://creativecommons.org/licenses/by/4.0/

## Test media and icon

`carrier.mp4`, the `sample_*` files and the app icon were made for this app with ffmpeg and Pillow
(`tools/make_media.sh`, `tools/make_icon.py`). No third-party material.

## Fun sounds

Twenty-four short sounds, `ios/Sources/Resources/sfx_<id>.m4a` (made by `tools/make_media.sh`, section "fun sounds").

Seven are recordings from Wikimedia Commons that their authors released under CC0 1.0 (public domain
dedication, https://creativecommons.org/publicdomain/zero/1.0/). The licence was read from each file's own
page on 2026-12-11. Changes made: cut to length, leading silence removed, short fade out, level set, AAC 96 kbps.

| File | Name in the app | Title | Author | Source | Licence |
|------|-----------------|-------|--------|--------|---------|
| `sfx_applause.m4a` | Applause | 277021 sandermotions applause-2.wav | Sandermotions | https://commons.wikimedia.org/wiki/File:277021_sandermotions_applause-2.wav | CC0 |
| `sfx_laughter.m4a` | Laughter | Short clip of girl laughing.wav | lmbubec | https://commons.wikimedia.org/wiki/File:Short_clip_of_girl_laughing.wav | CC0 |
| `sfx_drumroll.m4a` | Drum roll | Drum Roll Intro.ogg | Iwan Sounds and DIY | https://commons.wikimedia.org/wiki/File:Drum_Roll_Intro.ogg | CC0 |
| `sfx_camera.m4a` | Camera click | Auslösegeräusch SLR Serienaufnahme mit AF Schärfepriorität.ogg (one shutter release of the series) | Smial | https://commons.wikimedia.org/wiki/File:Ausl%C3%B6seger%C3%A4usch_SLR_Serienaufnahme_mit_AF_Sch%C3%A4rfepriorit%C3%A4t.ogg | CC0 |
| `sfx_birds.m4a` | Bird song | Black-capped Chickadee 201947598.wav (three bursts of song joined) | ngoomie | https://commons.wikimedia.org/wiki/File:Black-capped_Chickadee_201947598.wav | CC0 |
| `sfx_gong.m4a` | Big gong | Gong or bell vibrant (short).ogg | PDSounds (http://www.pdsounds.org/sounds/gong_or_bell_vibrant) | https://commons.wikimedia.org/wiki/File:Gong_or_bell_vibrant_(short).ogg | CC0 |
| `sfx_bikebell.m4a` | Bicycle bell | Bicycle-bell-1.wav | Soundscape_Leuphana | https://commons.wikimedia.org/wiki/File:Bicycle-bell-1.wav | CC0 |

Seventeen were made for this app with Python and numpy (`tools/make_sfx.py`), the last ten in version 1.6.
No third-party material.

| File | Name in the app | Author | Source | Licence |
|------|-----------------|--------|--------|---------|
| `sfx_whoosh.m4a` | Whoosh | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_pop.m4a` | Pop | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_tada.m4a` | Ta-da! | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_sparkle.m4a` | Magic sparkle | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_bell.m4a` | Temple bell | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_kiss.m4a` | Kiss | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_boing.m4a` | Boing | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_ding.m4a` | Right answer | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_harp.m4a` | Magic harp | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_rimshot.m4a` | Ba-dum-tss | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_sadhorn.m4a` | Sad trombone | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_fanfare.m4a` | Trumpet call | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_heartbeat.m4a` | Heartbeat | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_ticktock.m4a` | Tick tock | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_slideup.m4a` | Whistle up | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_slidedown.m4a` | Whistle down | Made for this app | `tools/make_sfx.py` | none needed |
| `sfx_levelup.m4a` | Well done! | Made for this app | `tools/make_sfx.py` | none needed |

`sample_green.mp4` (green screen test clip) was made for this app with ffmpeg. No third-party material.

## More music (downloaded inside the app)

The "More music" screen offers 48 more pieces by Kevin MacLeod, six for each of eight moods. They are
not inside the app. The list is `ios/Sources/Resources/music_library.json`; a piece is fetched from the
author's own site only when the person presses "Get it" (`ios/Sources/Store/MusicLibrary.swift`). It then
stays on the phone in `Documents/Music` and can be put on any video.

Licence: Creative Commons Attribution 4.0 International (CC BY 4.0), the same as the built-in tunes:
https://creativecommons.org/licenses/by/4.0/

Read again on the author's own pages on 2026-12-11:
- https://incompetech.com/music/royalty-free/licenses/ ("No charge. Requires that you credit the music.")
- https://incompetech.com/music/royalty-free/faq.html ("Licensed under Creative Commons: By Attribution 4.0", and
  on where the credit goes: "a credit needs to be placed such that a person who wants to know where the music
  came from should have no difficulty in finding it")

Where the app shows the credit: at the bottom of the "More music" screen, always in view, under the list of
titles: the author, the licence and the licence's address. Every entry of the list also carries its own
credit line (`credit` in the JSON).

Changes made (CC BY asks that changes are stated): none to the files. They are fetched and kept exactly as
the author publishes them (MP3). In a finished video a piece is mixed under the video's own sound at the
chosen loudness, cut to the video's length (or repeated when the video is longer) and faded out at the end.
A video that is shown in public should carry the credit too, for example in its description.

How the list was made: titles, file names and lengths come from the author's own catalogue data,
https://incompetech.com/music/royalty-free/pieces.json, read on 2026-12-11. The pieces were chosen by the
catalogue's descriptions, instruments and feel. Every address below was checked on 2026-12-11 without
downloading the file: a HEAD request answered HTTP 200, and the first bytes (a ranged request, HTTP 206)
are the start of an MP3 file. The server labels these files `application/octet-stream`, not `audio/mpeg`.

| Mood in the app | Title | Length | Author | Source | Licence |
|-----------------|-------|--------|--------|--------|---------|
| Happy | Carefree | 3:25 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Carefree.mp3 | CC BY 4.0 |
| Happy | Wallpaper | 3:40 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Wallpaper.mp3 | CC BY 4.0 |
| Happy | Happy Alley | 1:20 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Happy%20Alley.mp3 | CC BY 4.0 |
| Happy | Carpe Diem | 4:55 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Carpe%20Diem.mp3 | CC BY 4.0 |
| Happy | Sunshine | 3:22 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Sunshine%20A.mp3 | CC BY 4.0 |
| Happy | Easy Lemon | 2:06 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Easy%20Lemon.mp3 | CC BY 4.0 |
| Calm | Clear Air | 3:04 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Clear%20Air.mp3 | CC BY 4.0 |
| Calm | Morning | 2:33 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Morning.mp3 | CC BY 4.0 |
| Calm | Evening | 3:06 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Evening.mp3 | CC BY 4.0 |
| Calm | Dreamer | 3:24 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Dreamer.mp3 | CC BY 4.0 |
| Calm | Autumn Day | 3:05 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Autumn%20Day.mp3 | CC BY 4.0 |
| Calm | Water Lily | 2:24 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Water%20Lily.mp3 | CC BY 4.0 |
| Love | There is Romance | 3:18 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/There%20is%20Romance.mp3 | CC BY 4.0 |
| Love | Reawakening | 3:34 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Reawakening.mp3 | CC BY 4.0 |
| Love | Canon in D Major | 5:56 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Canon%20in%20D%20Major.mp3 | CC BY 4.0 |
| Love | Simple Duet | 3:19 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Simple%20Duet.mp3 | CC BY 4.0 |
| Love | Two Together | 1:57 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Two%20Together.mp3 | CC BY 4.0 |
| Love | Last Kiss Goodnight | 3:06 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Last%20Kiss%20Goodnight.mp3 | CC BY 4.0 |
| Festival | Vadodora | 3:43 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Vadodora.mp3 | CC BY 4.0 |
| Festival | Naraina | 3:31 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Naraina.mp3 | CC BY 4.0 |
| Festival | Jalandhar | 4:09 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Jalandhar.mp3 | CC BY 4.0 |
| Festival | Beachfront Celebration | 3:07 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Beachfront%20Celebration.mp3 | CC BY 4.0 |
| Festival | Leblon | 3:17 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Leblon.mp3 | CC BY 4.0 |
| Festival | Thatched Villagers | 4:05 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Thatched%20Villagers.mp3 | CC BY 4.0 |
| Prayer | Dhaka | 4:08 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Dhaka.mp3 | CC BY 4.0 |
| Prayer | Nu Flute | 1:23 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Nu%20Flute.mp3 | CC BY 4.0 |
| Prayer | Ripples | 3:25 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Ripples.mp3 | CC BY 4.0 |
| Prayer | River Fire | 6:40 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/River%20Fire.mp3 | CC BY 4.0 |
| Prayer | Meditation Impromptu 01 | 3:33 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Meditation%20Impromptu%2001.mp3 | CC BY 4.0 |
| Prayer | Enchanted Journey | 4:30 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Enchanted%20Journey.mp3 | CC BY 4.0 |
| Travel | On My Way | 4:13 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/On%20My%20Way.mp3 | CC BY 4.0 |
| Travel | Ave Marimba | 2:50 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Ave%20Marimba.mp3 | CC BY 4.0 |
| Travel | Skye Cuillin | 3:13 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Skye%20Cuillin.mp3 | CC BY 4.0 |
| Travel | Windswept | 3:28 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Windswept.mp3 | CC BY 4.0 |
| Travel | Porch Swing Days - slower | 3:36 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Porch%20Swing%20Days%20-%20slower.mp3 | CC BY 4.0 |
| Travel | Fretless | 5:36 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Fretless.mp3 | CC BY 4.0 |
| Children | Monkeys Spinning Monkeys | 2:05 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Monkeys%20Spinning%20Monkeys.mp3 | CC BY 4.0 |
| Children | Teddy Bear Waltz | 3:15 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Teddy%20Bear%20Waltz.mp3 | CC BY 4.0 |
| Children | Fluffing a Duck | 1:07 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Fluffing%20a%20Duck.mp3 | CC BY 4.0 |
| Children | Daily Beetle | 5:17 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Daily%20Beetle.mp3 | CC BY 4.0 |
| Children | Merry Go | 2:00 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Merry%20Go.mp3 | CC BY 4.0 |
| Children | Melodie Victoria | 4:01 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Melodie%20Victoria.mp3 | CC BY 4.0 |
| Tender | Touching Moments Two - Higher | 2:54 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Touching%20Moments%20Two%20-%20Higher.mp3 | CC BY 4.0 |
| Tender | At Rest | 3:27 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/At%20Rest.mp3 | CC BY 4.0 |
| Tender | Bittersweet | 3:22 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Bittersweet.mp3 | CC BY 4.0 |
| Tender | Promises to Keep | 5:04 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Promises%20to%20Keep.mp3 | CC BY 4.0 |
| Tender | Reminiscing | 2:32 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Reminiscing.mp3 | CC BY 4.0 |
| Tender | Awaiting Return | 1:45 | Kevin MacLeod | https://incompetech.com/music/royalty-free/mp3-royaltyfree/Awaiting%20Return.mp3 | CC BY 4.0 |

Credit in the form the author asks for (the licences page writes it this way for a list of titles):

```text
"Carefree", "Wallpaper", "Happy Alley", "Carpe Diem", "Sunshine", "Easy Lemon", "Clear Air", "Morning",
"Evening", "Dreamer", "Autumn Day", "Water Lily", "There is Romance", "Reawakening", "Canon in D Major",
"Simple Duet", "Two Together", "Last Kiss Goodnight", "Vadodora", "Naraina", "Jalandhar",
"Beachfront Celebration", "Leblon", "Thatched Villagers", "Dhaka", "Nu Flute", "Ripples", "River Fire",
"Meditation Impromptu 01", "Enchanted Journey", "On My Way", "Ave Marimba", "Skye Cuillin", "Windswept",
"Porch Swing Days - slower", "Fretless", "Monkeys Spinning Monkeys", "Teddy Bear Waltz",
"Fluffing a Duck", "Daily Beetle", "Merry Go", "Melodie Victoria", "Touching Moments Two - Higher",
"At Rest", "Bittersweet", "Promises to Keep", "Reminiscing", "Awaiting Return"
Kevin MacLeod (incompetech.com)
Licensed under Creative Commons: By Attribution 4.0
https://creativecommons.org/licenses/by/4.0/
```

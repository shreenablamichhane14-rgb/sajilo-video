#!/usr/bin/env bash
# Makes the media that ships inside the app: test samples, the carrier clip and the tunes.
# For the record; nothing runs this automatically. Needs ffmpeg, ffprobe, curl, Python 3 with Pillow.
# Usage:  bash tools/make_media.sh [work-folder]
# The icon is made by tools/make_icon.py.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RES="$ROOT/ios/Sources/Resources"
WORK="${1:-$(mktemp -d)}"
DL="$WORK/dl"          # downloaded music: untrusted, only ever passed to ffmpeg / ffprobe
mkdir -p "$RES" "$WORK/v" "$DL"
FONT_SRC="${FONT_SRC:-C:/Windows/Fonts/arialbd.ttf}"   # any bold sans font works
cp "$FONT_SRC" "$WORK/v/font.ttf"
FF="ffmpeg -hide_banner -loglevel error -y"

# ---------- carrier: black 64x64, 60 s, 10 fps, keyframe every second, no audio ----------
$FF -f lavfi -i "color=c=black:s=64x64:r=10:d=60" -c:v libx264 -preset veryslow -crf 30 \
  -pix_fmt yuv420p -g 10 -keyint_min 10 -sc_threshold 0 -bf 0 -an \
  -map_metadata -1 -movflags +faststart "$RES/carrier.mp4"

# ---------- video samples ----------
# Bands: top 12 percent solid red with the word TOP, bottom 12 percent solid blue.
# lutrgb lifts green in the pattern so that pure red and pure blue exist ONLY in the bands.
# drawtext wants a font path without a drive colon, so run inside the work folder.
cd "$WORK/v"

# landscape 640x360, 4 s, 30 fps, 440 Hz tone. 12 percent of 360 = 43 px.
$FF -f lavfi -i "testsrc2=s=640x360:r=30:d=4" -f lavfi -i "sine=frequency=440:sample_rate=44100:duration=4" \
  -vf "lutrgb=g='max(val,90)',drawbox=x=0:y=0:w=iw:h=43:color=0xFF0000:t=fill,drawbox=x=0:y=ih-43:w=iw:h=43:color=0x0000FF:t=fill,drawtext=fontfile=font.ttf:text=TOP:fontcolor=white:fontsize=36:x=(w-text_w)/2:y=(43-text_h)/2,format=yuv420p" \
  -c:v libx264 -preset veryslow -crf 30 -g 30 -keyint_min 30 -sc_threshold 0 \
  -c:a aac -b:a 48k -ac 1 -shortest -map_metadata -1 -movflags +faststart "$RES/sample_landscape.mp4"

# portrait: draw the UPRIGHT 360x640 picture, turn it 90 degrees counter-clockwise so it is
# stored 640x360, then tag it so players turn it back (the iPhone portrait form).
# 12 percent of 640 = 77 px.
$FF -f lavfi -i "testsrc2=s=360x640:r=30:d=3" -f lavfi -i "sine=frequency=660:sample_rate=44100:duration=3" \
  -vf "lutrgb=g='max(val,90)',drawbox=x=0:y=0:w=iw:h=77:color=0xFF0000:t=fill,drawbox=x=0:y=ih-77:w=iw:h=77:color=0x0000FF:t=fill,drawtext=fontfile=font.ttf:text=TOP:fontcolor=white:fontsize=56:x=(w-text_w)/2:y=(77-text_h)/2,transpose=2,format=yuv420p" \
  -c:v libx264 -preset veryslow -crf 30 -g 30 -keyint_min 30 -sc_threshold 0 \
  -c:a aac -b:a 48k -ac 1 -shortest -map_metadata -1 stored_landscape.mp4
$FF -display_rotation:v:0 -90 -i stored_landscape.mp4 -c copy -map_metadata -1 -movflags +faststart "$RES/sample_portrait.mov"

# ---------- photo samples ----------
python - "$RES" "$WORK/v/font.ttf" <<'PY'
import sys
from PIL import Image, ImageDraw, ImageFont, ImageOps

res, font_path = sys.argv[1], sys.argv[2]


def picture(w: int, h: int, band_text: str) -> Image.Image:
    """Upright picture: red band on top, blue band at the bottom, a varied pattern between."""
    band = round(h * 0.12)
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            px[x, y] = (40 + 180 * x // w, 60 + 150 * y // h, 200 - 150 * x // w)
    d = ImageDraw.Draw(img)
    colours = [(255, 255, 255), (255, 220, 0), (0, 200, 200), (0, 180, 0), (200, 0, 200), (20, 20, 20)]
    bw = w // len(colours)
    for i, c in enumerate(colours):  # colour bars in the lower middle
        d.rectangle([i * bw + 20, h * 0.60, (i + 1) * bw - 20, h * 0.80], fill=c)
    d.ellipse([w * 0.5 - h * 0.11, h * 0.36, w * 0.5 + h * 0.11, h * 0.58], outline=(255, 255, 255), width=10)
    d.rectangle([0, 0, w, band - 1], fill=(255, 0, 0))
    d.rectangle([0, h - band, w, h], fill=(0, 0, 255))
    f = ImageFont.truetype(font_path, int(band * 0.7))
    d.text((w / 2, band / 2), band_text, font=f, fill=(255, 255, 255), anchor="mm")
    f2 = ImageFont.truetype(font_path, int(h * 0.11))
    d.text((w / 2, h * 0.25), "PHOTO", font=f2, fill=(255, 255, 255), anchor="mm",
           stroke_width=4, stroke_fill=(0, 0, 0))
    return img


# plain landscape photo, no EXIF at all
picture(1200, 900, "TOP").save(f"{res}/sample_photo.jpg", quality=80, optimize=True)

# iPhone style portrait: upright is 900x1200; stored turned 90 degrees counter-clockwise
# (1200x900 pixels) with EXIF Orientation 6, which tells viewers to turn it clockwise again.
upright = picture(900, 1200, "PHOTO TOP")
stored = upright.rotate(90, expand=True)
assert stored.size == (1200, 900)
exif = Image.Exif()
exif[0x0112] = 6
stored.save(f"{res}/sample_photo_exif6.jpg", quality=80, optimize=True, exif=exif)

check = Image.open(f"{res}/sample_photo_exif6.jpg")
assert check.size == (1200, 900) and check.getexif()[0x0112] == 6
shown = ImageOps.exif_transpose(check)
assert shown.size == (900, 1200)
r, g, b = shown.getpixel((60, 30))
assert r > 200 and g < 60 and b < 60, "red must be on top"
r, g, b = shown.getpixel((60, 1170))
assert b > 200 and r < 60 and g < 60, "blue must be at the bottom"
PY

# ---------- background music ----------
# Kevin MacLeod, incompetech.com, Creative Commons Attribution 4.0 (confirmed on
# https://incompetech.com/music/royalty-free/faq.html). See CREDITS.md.
# id | file name on the site | seconds kept | extra gain in dB after loudnorm (measured, to land on -16)
TUNES="
happy|Carefree|70|0
calm|Dreamy%20Flashback|70|0
warm|Heartwarming|70|1.2
festive|Life%20of%20Riley|70|0
raga|Jalandhar|70|0
"
for row in $TUNES; do
  IFS='|' read -r id name secs gain <<<"$row"
  src="$DL/$id.mp3"
  [ -s "$src" ] || curl -fsS -m 180 -A "media-fetch/1.0" -o "$src" \
    "https://incompetech.com/music/royalty-free/mp3-royaltyfree/$name.mp3"
  fade=$((secs - 2))
  # first 70 s, 2 s fade out, loudness to about -16 LUFS, AAC-LC 96 kbps 44.1 kHz stereo
  $FF -i "$src" -map 0:a:0 -t "$secs" \
    -af "afade=t=in:st=0:d=0.05,afade=t=out:st=$fade:d=2,loudnorm=I=-16:TP=-1.5:LRA=11,volume=${gain}dB" \
    -ar 44100 -ac 2 -c:a aac -b:a 96k -map_metadata -1 -movflags +faststart "$RES/tune_$id.m4a"
done

# ---------- facts ----------
cd "$RES"
for f in carrier.mp4 sample_landscape.mp4 sample_portrait.mov tune_*.m4a; do
  echo "== $f $(stat -c %s "$f") bytes"
  ffprobe -v error -show_entries "format=duration:stream=codec_name,profile,pix_fmt,width,height,r_frame_rate,sample_rate,channels,bit_rate:stream_side_data=rotation" -of compact=nk=0 "$f"
done
ls -l sample_photo*.jpg

# fun sounds
# Short sounds the user can drop on the video: ios/Sources/Resources/sfx_<id>.m4a, AAC-LC 96 kbps 44.1 kHz mono,
# leading silence cut, short fade out, peak about -2 dBFS. Catalogue: ios/Sources/Core/BuiltInSoundCatalog.swift.
# Seventeen are synthesised (tools/make_sfx.py, numpy): whoosh, pop, tada, sparkle, bell, kiss, boing, and since 1.6
# ding, harp, rimshot, sadhorn, fanfare, heartbeat, ticktock, slideup, slidedown, levelup. Those ten keep 23 ms of
# silence in front on purpose (one AAC frame: the encoder codes a sound that starts at the first sample badly).
# Seven are CC0 recordings from Wikimedia Commons, licence read from each file's own page on 2026-12-11 (see
# CREDITS.md). Downloads are untrusted: ffmpeg / ffprobe only.
SFX_DL="$WORK/dl_sfx"; SFX_W="$WORK/sfx"
mkdir -p "$SFX_DL" "$SFX_W/syn"
python "$ROOT/tools/make_sfx.py" "$SFX_W/syn"

# id | file name on Commons | start s | length s | fade out s | filter before the cut
# (birds: the three bursts of song are joined, the quiet between them is left out)
SFX_SOURCES="
applause|277021_sandermotions_applause-2.wav|0.35|4.6|0.9|anull
laughter|Short_clip_of_girl_laughing.wav|0.33|0.95|0.08|highpass=f=120
drumroll|Drum_Roll_Intro.ogg|0|3.98|0.12|anull
camera|Ausl%C3%B6seger%C3%A4usch_SLR_Serienaufnahme_mit_AF_Sch%C3%A4rfepriorit%C3%A4t.ogg|0.085|0.31|0.05|anull
birds|Black-capped_Chickadee_201947598.wav|0|3.3|0.3|highpass=f=900,aselect='between(t\,0.15\,1.5)+between(t\,6.3\,7.45)+between(t\,9.5\,10.35)',asetpts=N/SR/TB
gong|Gong_or_bell_vibrant_(short).ogg|0.27|5.3|1.2|anull
bikebell|Bicycle-bell-1.wav|0|1.3|0.25|highpass=f=300
"
while IFS='|' read -r id name ss len fade pre; do
  [ -n "$id" ] || continue
  ext="${name##*.}"; src="$SFX_DL/$id.$ext"
  [ -s "$src" ] || { curl -fsSL -m 120 -A "media-fetch/1.0" -o "$src" \
    "https://commons.wikimedia.org/wiki/Special:FilePath/$name"; sleep 3; }
  st=$(python -c "print(round($len-$fade,3))")
  $FF -i "$src" -map 0:a:0 -af "$pre,atrim=start=$ss:duration=$len,asetpts=PTS-STARTPTS,afade=t=in:d=0.004,afade=t=out:st=$st:d=$fade" \
    -ac 1 -ar 44100 -c:a pcm_s24le "$SFX_W/$id.wav"
done <<<"$SFX_SOURCES"
cp "$SFX_W"/syn/*.wav "$SFX_W/"

# peak to -2 dBFS: measure, gain, encode, then measure the ENCODED file and correct once (AAC moves peaks)
peak_of() { ffmpeg -hide_banner -i "$1" -af volumedetect -f null - 2>&1 | sed -n 's/.*max_volume: \(.*\) dB/\1/p'; }
for wav in "$SFX_W"/*.wav; do
  id="$(basename "$wav" .wav)"; out="$RES/sfx_$id.m4a"
  gain=$(python -c "print(round(-2.0-($(peak_of "$wav")),2))")
  for pass in 1 2; do
    $FF -i "$wav" -af "volume=${gain}dB" -ar 44100 -ac 1 -c:a aac -b:a 96k -map_metadata -1 -movflags +faststart "$out"
    gain=$(python -c "print(round($gain-2.0-($(peak_of "$out")),2))")
  done
done

# green screen test clip: flat green (0,255,0), a solid red 160x160 square in the exact centre, quiet 550 Hz tone
$FF -f lavfi -i "color=c=0x00FF00:s=640x360:r=30:d=3" -f lavfi -i "sine=frequency=550:sample_rate=44100:duration=3" \
  -vf "drawbox=x=240:y=100:w=160:h=160:color=0xFF0000:t=fill,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p" \
  -af "volume=-20dB" -c:v libx264 -preset veryslow -crf 20 -g 30 -bf 0 \
  -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv \
  -c:a aac -b:a 48k -ac 1 -shortest -map_metadata -1 -movflags +faststart "$RES/sample_green.mp4"

cd "$RES"
for f in sfx_*.m4a sample_green.mp4; do
  echo "== $f $(stat -c %s "$f") bytes $(ffprobe -v error -show_entries format=duration:stream=codec_name,profile,sample_rate,channels -of csv=p=0 "$f" | tr '\n' ' ')"
  ffmpeg -hide_banner -i "$f" -af volumedetect -vn -f null - 2>&1 | grep -E "mean_volume|max_volume"
done
echo "all sfx: $(cat sfx_*.m4a | wc -c) bytes"

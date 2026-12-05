#!/bin/bash
set +m

# ═══════════════════════════════════════════════════
#  SXB Broadcast — V22 (Smart Takeover)
# ═══════════════════════════════════════════════════

STREAMER="Hook"
TITLE_AR="بث دربحه في البايو"
SUBTITLE_AR="تكبيس عشان البث يستمر وما ينحضر"
LOGO_URL="https://h.top4top.io/p_3966xt60d0.png"
UA="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

RESTREAM_KEY="${RESTREAM_KEY:-re_12215822_event7443f45547114c8aaf6a9153b0da6831}"
[ -z "$RESTREAM_KEY" ] && { echo "❌ مفتاح Restream فارغ"; exit 1; }

RESTREAM_URL="rtmp://live.restream.io/live/$RESTREAM_KEY"
WORKDIR="/tmp/standby_sxb"
mkdir -p "$WORKDIR"

# ═══════════════════════════════════════════════════
#  ⭐ إعدادات النص العلوي
# ═══════════════════════════════════════════════════
OVERLAY_MODE="B"  # إذا صار تعليق، خله B عشان يطفي النص ويرتاح السيرفر
OVERLAY_TEXT="بث دربحه بالبايو في قناتي اليوتيوب"   
OVERLAY_COLOR="ff0000"             
OVERLAY_FONT_SIZE="45"            
OVERLAY_INTERVAL_MIN="5"          
OVERLAY_DURATION_SEC="0"         
OVERLAY_Y_POS="15"                

build_overlay_filter() {
    [ "$OVERLAY_MODE" = "A" ] || { echo ""; return; }

    local enable="1"
    if [ "${OVERLAY_DURATION_SEC:-0}" -gt 0 ] 2>/dev/null; then
        local interval_s=$(( ${OVERLAY_INTERVAL_MIN:-5} * 60 ))
        enable="lt(mod(t,${interval_s}),${OVERLAY_DURATION_SEC})"
    fi

    local tf="$WORKDIR/overlay.txt"
    printf '%s' "$OVERLAY_TEXT" > "$tf"

    echo "drawtext=fontfile=$HOME/.fonts/Changa-Bold.ttf:textfile='$tf':fontcolor=${OVERLAY_COLOR:-white}:fontsize=${OVERLAY_FONT_SIZE:-60}:x=(w-text_w)/2:y=${OVERLAY_Y_POS:-80}:borderw=3:bordercolor=black@0.8:shadowx=2:shadowy=2:shadowcolor=black@0.6:text_shaping=1:enable='$enable'"
}

# 1. توليد شاشة الانتظار
if [ ! -f "$WORKDIR/standby.ts" ]; then
    echo "🎨 تصميم شاشة الانتظار..."
    cat > /tmp/make_ui.py <<'PYEOF'
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import urllib.request, io, os
import arabic_reshaper
from bidi.algorithm import get_display

W, H = 1920, 1080
WORKDIR = os.environ["WORKDIR"]
FONT_AR = os.path.expanduser("~/.fonts/Changa-Bold.ttf")
FONT_EN = os.path.expanduser("~/.fonts/Orbitron-Bold.ttf")
TITLE = os.environ.get("TITLE_AR", "توقف البث")
SUBTITLE = os.environ.get("SUBTITLE_AR", "جاري الانتظار...")
STREAMER = os.environ.get("STREAMER", "DRB7H")
LOGO_URL = os.environ.get("LOGO_URL", "https://h.top4top.io/p_3966xt60d0.png")

def ar(text):
    return get_display(arabic_reshaper.reshape(text))

def load_font(path, size):
    try:
        return ImageFont.truetype(path, size)
    except:
        return ImageFont.load_default()

bg = Image.new("RGB", (W, H), (10, 10, 15))
glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
gd.ellipse([W - 1400, H - 1400, W + 400, H + 400], fill=(80, 0, 150, 220))
gd.ellipse([W - 700, H - 700, W + 200, H + 200], fill=(180, 70, 255, 255))
glow = glow.filter(ImageFilter.GaussianBlur(280))
bg = bg.convert("RGBA")
bg = Image.alpha_composite(bg, glow)

grid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(grid)
for x in range(0, W, 120): gd.line([(x,0),(x,H)], fill=(255, 255, 255, 8), width=1)
for y in range(0, H, 120): gd.line([(0,y),(W,y)], fill=(255, 255, 255, 8), width=1)
bg = Image.alpha_composite(bg, grid)

d = ImageDraw.Draw(bg)

try:
    req = urllib.request.Request(LOGO_URL, headers={"User-Agent": "Mozilla/5.0"})
    logo = Image.open(io.BytesIO(urllib.request.urlopen(req, timeout=10).read())).convert("RGBA")
    logo = logo.resize((350, int(logo.height * (350 / logo.width))), Image.LANCZOS)
    logo_glow = logo.filter(ImageFilter.GaussianBlur(40))
    logo_y = H//2 - 250
    bg.alpha_composite(logo_glow, ((W//2 - 175) + 10, logo_y + 10))
    bg.alpha_composite(logo, ((W//2 - 175), logo_y))
except Exception: pass

center_x = W // 2
font_respect = load_font(FONT_EN, 100)
d.text((center_x, 550), "RESPECT", font=font_respect, fill=(255, 255, 255, 255), anchor="mm")

font_arabic = load_font(FONT_AR, 60)
d.text((center_x, 650), ar("ريسبكت"), font=font_arabic, fill=(255, 255, 255, 255), anchor="mm")

font_title = load_font(FONT_AR, 50)
d.text((center_x, 730), ar(TITLE), font=font_title, fill=(212, 179, 255, 255), anchor="mm")

font_streamer = load_font(FONT_EN, 80)
d.text((center_x, 830), STREAMER, font=font_streamer, fill=(255, 120, 255, 255), anchor="mm")

bg.convert("RGB").save(f"{WORKDIR}/bg.png")
PYEOF

    WORKDIR="$WORKDIR" STREAMER="$STREAMER" TITLE_AR="$TITLE_AR" SUBTITLE_AR="$SUBTITLE_AR" LOGO_URL="$LOGO_URL" python3 /tmp/make_ui.py
    
    ffmpeg -y -hide_banner -loglevel warning -loop 1 -framerate 60 -i "$WORKDIR/bg.png" \
        -f lavfi -i "anullsrc=r=44100:cl=stereo" -t 4 \
        -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 120 -r 60 \
        -c:a aac -b:a 128k -ar 44100 -ac 2 -shortest \
        -f mpegts "$WORKDIR/standby.ts"
fi

# ═══════════════════════════════════════════════════
#  منطق التسليم والتسلّم (تم تصحيحه)
# ═══════════════════════════════════════════════════
echo "🔍 البحث عن رنات قديمة شغالة..."
# ⬇️ تم تغيير main.yml إلى stream.yml ⬇️
OLD_RUNS=$(gh run list --workflow="stream.yml" --status=in_progress --json databaseId --jq '.[].databaseId' 2>/dev/null | awk -v m="$GITHUB_RUN_ID" '$1 != m')

if [ -n "$OLD_RUNS" ]; then
    for R in $OLD_RUNS; do
        echo "🔪 جاري إلغاء الرون القديم: $R"
        timeout 10 gh run cancel "$R" 2>/dev/null || true
    done
    
    # انتظار ذكي: ننتظر لحد ما يختفي الرون القديم من قائمة in_progress
    echo "⏳ انتظار إغلاق الرون القديم بالكامل..."
    for i in {1..30}; do
        STILL_RUNNING=$(gh run list --workflow="stream.yml" --status=in_progress --json databaseId --jq '.[].databaseId' 2>/dev/null | awk -v m="$GITHUB_RUN_ID" '$1 != m')
        if [ -z "$STILL_RUNNING" ]; then
            echo "✅ الرون القديم انتهى."
            break
        fi
        sleep 1
    done
    sleep 3
else
    echo "✅ لا يوجد رون قديم."
fi

# ═══════════════════════════════════════════════════
#  دوال البث
# ═══════════════════════════════════════════════════
LIVE_PID=""
STANDBY_PID=""

kill_all() {
    if [ -n "$STANDBY_PID" ]; then
        kill -TERM "$STANDBY_PID" 2>/dev/null
        wait "$STANDBY_PID" 2>/dev/null
        STANDBY_PID=""
    fi
    pkill -P $$ 2>/dev/null
}

stream_live() {
    echo "🔴 بث مباشر: $STREAMER"

    local OVERLAY_FILTER
    OVERLAY_FILTER=$(build_overlay_filter)

    local VF="scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2"
    if [ -n "$OVERLAY_FILTER" ]; then
        VF="$VF,$OVERLAY_FILTER"
    fi

    streamlink --http-header "User-Agent=$UA" "https://kick.com/$STREAMER" best --stdout 2>/dev/null | \
    ffmpeg -hide_banner -loglevel warning -nostdin \
        -thread_queue_size 512 \
        -fflags +genpts+discardcorrupt \
        -err_detect ignore_err \
        -i pipe:0 \
        -vf "$VF" \
        -c:v libx264 -preset ultrafast -tune zerolatency -threads 2 -pix_fmt yuv420p -g 60 -maxrate 8000k -bufsize 16000k \
        -af "volume=1.1,alimiter=limit=0.95" \
        -c:a aac -b:a 160k -ar 44100 -ac 2 \
        -max_muxing_queue_size 4096 -flvflags no_duration_filesize \
        -f flv "$RESTREAM_URL"
}

stream_standby_bg() {
    local REMAINING=$1
    echo "⏳ إرسال شاشة الانتظار (الوقت المتبقي: $REMAINING ثانية)..."

    local OVERLAY_FILTER
    OVERLAY_FILTER=$(build_overlay_filter)

    local FULL_VF="drawtext=fontfile=$HOME/.fonts/Orbitron-Bold.ttf:text='%{eif\:floor(${REMAINING}-t)/60\:d\:2}\:%{eif\:mod(${REMAINING}-t\,60)\:d\:2}':x=w-tw-100:y=100:fontsize=70:fontcolor=red:box=1:boxcolor=black@0.5"

    if [ -n "$OVERLAY_FILTER" ]; then
        FULL_VF="$FULL_VF,$OVERLAY_FILTER"
    fi

    ffmpeg -hide_banner -loglevel warning -nostdin \
        -re -stream_loop -1 -i "$WORKDIR/standby.ts" \
        -vf "$FULL_VF" \
        -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 60 -r 30 -threads 1 \
        -c:a aac -b:a 128k -ar 44100 -ac 2 \
        -f flv "$RESTREAM_URL" >/tmp/standby.log 2>&1 &
    STANDBY_PID=$!
}

# ═══════════════════════════════════════════════════
#  الحلقة الرئيسية
# ═══════════════════════════════════════════════════
echo "🚀 بدء المراقبة..."

OFFLINE_START=0
MAX_OFFLINE=1800
CURRENT_MODE=""

trap 'kill_all; exit 0' INT TERM

while true; do
    NOW=$(date +%s)
    
    IS_LIVE=$(curl -s -m 5 -A "$UA" "https://kick.com/api/v2/channels/$STREAMER" | grep -o '"is_live":true')

    if [ -n "$IS_LIVE" ]; then
        OFFLINE_START=0
        if [ "$CURRENT_MODE" != "LIVE" ]; then
            kill_all
            CURRENT_MODE="LIVE"
            stream_live
            echo "⚠️ انقطع البث. إعادة المحاولة بعد 3 ثواني..."
            sleep 3
        else
            stream_live
            sleep 3
        fi
    else
        if [ "$CURRENT_MODE" = "LIVE" ]; then
            kill_all
            OFFLINE_START=$NOW
            CURRENT_MODE=""
            echo "📴 الستريمر طفى بثه."
        fi

        if [ "$OFFLINE_START" -eq 0 ]; then
            if [ "$CURRENT_MODE" != "INIT_OFFLINE" ]; then
                echo "💤 في انتظار بدء البث (لا يتم إرسال شي)..."
                kill_all
                CURRENT_MODE="INIT_OFFLINE"
            fi
            sleep 10
        else
            REMAINING=$((MAX_OFFLINE - (NOW - OFFLINE_START)))
            if [ "$REMAINING" -le 0 ]; then
                if [ "$CURRENT_MODE" != "DEAD" ]; then
                    echo "🛑 الستريمر طافي منذ 30 دقيقة. قطع الإرسال."
                    kill_all
                    CURRENT_MODE="DEAD"
                fi
                sleep 10
            else
                if [ "$CURRENT_MODE" != "STANDBY" ]; then
                    kill_all
                    stream_standby_bg "$REMAINING"
                    CURRENT_MODE="STANDBY"
                elif [ -z "$STANDBY_PID" ] || ! kill -0 "$STANDBY_PID" 2>/dev/null; then
                    echo "⚠️ شاشة الانتظار توقفت. إعادة التشغيل..."
                    stream_standby_bg "$REMAINING"
                fi
                sleep 10
            fi
        fi
    fi
done

#!/bin/bash
set +m

# ═══════════════════════════════════════════════════
#  Seagull Broadcast — V28 (Final Working Version)
# ═══════════════════════════════════════════════════

STREAMER="Seagull"
TITLE_AR="بث ستيف | سيقل"
SUBTITLE_AR="تكبيس عشان البث يستمر وما ينحضر"
UA="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

RESTREAM_KEY="${RESTREAM_KEY:-re_12688978_event4bf619a154df42af8e26e9da0d357d80}"
[ -z "$RESTREAM_KEY" ] && { echo "❌ مفتاح Restream فارغ"; exit 1; }

RESTREAM_URL="rtmp://live.restream.io/live/$RESTREAM_KEY"
WORKDIR="/tmp/standby_seagull"
mkdir -p "$WORKDIR"

# ⬇️⬇️⬇️ مدة الانتظار (1200 ثانية = 20 دقيقة) ⬇️⬇️⬇️
MAX_OFFLINE=1200 

FIFO="/tmp/relay_$$.ts"

# 1. تصميم خلفية شاشة الانتظار
if [ ! -f "$WORKDIR/standby_bg.png" ]; then
    echo "🎨 تصميم الخلفية..."
    cat > /tmp/make_bg.py <<'PYEOF'
from PIL import Image, ImageDraw, ImageFilter
W, H = 1920, 1080
WORKDIR = "/tmp/standby_seagull"
bg = Image.new("RGB", (W, H), (15, 0, 25))
glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
gd.ellipse([-200, -200, 500, 500], fill=(255, 215, 0, 50)) 
gd.ellipse([W-500, H-500, W+200, H+200], fill=(255, 215, 0, 50)) 
glow = glow.filter(ImageFilter.GaussianBlur(300))
bg = bg.convert("RGBA")
bg = Image.alpha_composite(bg, glow)
grid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(grid)
for x in range(0, W, 100): gd.line([(x,0),(x,H)], fill=(255, 215, 0, 6), width=1)
for y in range(0, H, 100): gd.line([(0,y),(W,y)], fill=(255, 215, 0, 6), width=1)
bg = Image.alpha_composite(bg, grid)
bg.convert("RGB").save(f"{WORKDIR}/standby_bg.png")
PYEOF
    python3 /tmp/make_bg.py
fi

echo "$TITLE_AR" > "$WORKDIR/title.txt"
echo "جاري انتظار عودة البث..." > "$WORKDIR/sub.txt"

# 2. تنظيف الرنات القديمة
echo "🔍 البحث عن رنات قديمة..."
OLD_RUNS=$(gh run list --workflow="stream.yml" --status=in_progress --json databaseId --jq '.[].databaseId' 2>/dev/null | awk -v m="$GITHUB_RUN_ID" '$1 != m')

if [ -n "$OLD_RUNS" ]; then
    for R in $OLD_RUNS; do
        timeout 10 gh run cancel "$R" 2>/dev/null || true
    done
    for i in {1..20}; do
        STILL_RUNNING=$(gh run list --workflow="stream.yml" --status=in_progress --json databaseId --jq '.[].databaseId' 2>/dev/null | awk -v m="$GITHUB_RUN_ID" '$1 != m')
        if [ -z "$STILL_RUNNING" ]; then break; fi
        sleep 1
    done
    sleep 2
fi

pkill -9 -f "ffmpeg" 2>/dev/null
pkill -9 -f "streamlink" 2>/dev/null
pkill -9 -f "yt-dlp" 2>/dev/null
rm -f /tmp/relay*.ts 2>/dev/null

# 3. إنشاء الأنبوب
mkfifo "$FIFO"
sleep 999999 > "$FIFO" &
KEEPER_PID=$!

# 4. تشغيل اتصال ريستريم الدائم (المخرج)
echo "🎬 تشغيل اتصال ريستريم الدائم..."
(
    while true; do
        ffmpeg -hide_banner -loglevel warning -nostdin \
            -thread_queue_size 512 -fflags +genpts+discardcorrupt -err_detect ignore_err \
            -f mpegts -i "$FIFO" \
            -c:v copy -c:a aac -b:a 160k -ar 44100 -ac 2 \
            -max_muxing_queue_size 4096 -flvflags no_duration_filesize \
            -f flv "$RESTREAM_URL"
        sleep 2
    done
) > /dev/null 2>&1 &
OUTPUT_PID=$!

PRODUCER_PID=""

kill_producer() {
    if [ -n "$PRODUCER_PID" ]; then
        kill -TERM "$PRODUCER_PID" 2>/dev/null
        sleep 1
        kill -KILL "$PRODUCER_PID" 2>/dev/null
        wait "$PRODUCER_PID" 2>/dev/null
        PRODUCER_PID=""
    fi
    pkill -f "kick.com/$STREAMER" 2>/dev/null
}

start_live() {
    echo "🔴 بدء سحب البث من كيك..."
    (
        # التحقق من وجود yt-dlp أولاً
        if command -v yt-dlp >/dev/null 2>&1; then
            yt-dlp --no-warnings --quiet --no-check-certificates -f "best[protocol^=m3u8]/best" -o - "https://kick.com/$STREAMER" 2>/tmp/yt_err.log | \
            ffmpeg -hide_banner -loglevel warning -nostdin \
                -thread_queue_size 512 -fflags +genpts+discardcorrupt -err_detect ignore_err \
                -i pipe:0 -c:v copy -c:a aac -b:a 160k -ar 44100 -ac 2 \
                -f mpegts "$FIFO" 2>/tmp/ff_err.log
        else
            echo "⚠️ yt-dlp غير متوفر، استخدام streamlink..." >> /tmp/prod.log
            streamlink --http-header "User-Agent=$UA" --http-header "Referer=https://kick.com/" --http-header "Origin=https://kick.com" --stream-timeout 60 --retry-streams 5 --retry-max 10 "https://kick.com/$STREAMER" best --stdout 2>/tmp/sl_err.log | \
            ffmpeg -hide_banner -loglevel warning -nostdin \
                -thread_queue_size 512 -fflags +genpts+discardcorrupt -err_detect ignore_err \
                -i pipe:0 -c:v copy -c:a aac -b:a 160k -ar 44100 -ac 2 \
                -f mpegts "$FIFO" 2>/tmp/ff_err.log
        fi
    ) > /dev/null 2>&1 &
    PRODUCER_PID=$!
}

start_standby() {
    local REMAINING=$1
    echo "⏳ بدء شاشة الانتظار (متبقي: $REMAINING ثانية)..."
    (
        ffmpeg -hide_banner -loglevel warning -nostdin \
            -re -loop 1 -i "$WORKDIR/standby_bg.png" \
            -f lavfi -i "anullsrc=r=44100:cl=stereo" \
            -vf "drawtext=fontfile=$HOME/.fonts/Orbitron-Bold.ttf:text='$STREAMER':fontcolor=#FFD700:fontsize=160:x=(w-text_w)/2:y=(h/2)-150:borderw=4:bordercolor=black, \
                 drawtext=fontfile=$HOME/.fonts/Changa-Bold.ttf:textfile='$WORKDIR/title.txt':fontcolor=white:fontsize=80:x=(w-text_w)/2:y=(h/2)+50:text_shaping=1:borderw=4:bordercolor=black, \
                 drawtext=fontfile=$HOME/.fonts/Changa-Bold.ttf:textfile='$WORKDIR/sub.txt':fontcolor=#c084fc:fontsize=60:x=(w-text_w)/2:y=(h/2)+180:text_shaping=1:borderw=4:bordercolor=black, \
                 drawtext=fontfile=$HOME/.fonts/Orbitron-Bold.ttf:text='%{eif\:floor(${REMAINING}-t)/60\:d\:2}\:%{eif\:mod(${REMAINING}-t\,60)\:d\:2}':x=(w-text_w)/2:y=h-250:fontsize=110:fontcolor=#FFD700:box=1:boxcolor=black@0.5:boxborderw=20" \
            -c:v libx264 -preset ultrafast -tune zerolatency -threads 1 -pix_fmt yuv420p -g 60 -r 30 \
            -c:a aac -b:a 128k -ar 44100 -ac 2 \
            -t "$REMAINING" -f mpegts "$FIFO" 2>/tmp/ff_standby_err.log
    ) > /dev/null 2>&1 &
    PRODUCER_PID=$!
}

sleep 2
echo "🚀 بدء المراقبة..."
trap 'kill_producer; kill $OUTPUT_PID $KEEPER_PID 2>/dev/null; rm -f "$FIFO"; exit 0' INT TERM

MODE="INIT"
OFFLINE_START=0

while true; do
    NOW=$(date +%s)
    IS_LIVE=$(curl -s -m 5 -A "$UA" "https://kick.com/api/v2/channels/$STREAMER" | grep -o '"is_live":true')

    if [ -n "$IS_LIVE" ]; then
        OFFLINE_START=0
        if [ "$MODE" != "LIVE" ]; then
            echo "🟢 الستريمر متصل! بدء السحب..."
            kill_producer
            start_live
            MODE="LIVE"
        elif [ -z "$PRODUCER_PID" ] || ! kill -0 "$PRODUCER_PID" 2>/dev/null; then
            echo "⚠️ انقطع السحب، إعادة المحاولة بعد 10 ثواني..."
            # طباعة سبب الخطأ
            tail -n 1 /tmp/yt_err.log 2>/dev/null
            tail -n 1 /tmp/sl_err.log 2>/dev/null
            sleep 10 
            start_live
        fi
        sleep 5
    else
        if [ "$MODE" = "LIVE" ]; then
            echo "📴 طفى البث! بدء العداد (20 دقيقة)..."
            OFFLINE_START=$NOW
            kill_producer
            start_standby "$MAX_OFFLINE"
            MODE="STANDBY"
        elif [ "$MODE" = "STANDBY" ]; then
            ELAPSED=$((NOW - OFFLINE_START))
            REMAINING=$((MAX_OFFLINE - ELAPSED))
            if [ "$REMAINING" -le 0 ]; then
                echo "🛑 انتهى الوقت. إيقاف الإرسال..."
                kill_producer
                MODE="DEAD"
            elif [ -z "$PRODUCER_PID" ] || ! kill -0 "$PRODUCER_PID" 2>/dev/null; then
                echo "⚠️ توقفت شاشة الانتظار، إعادة التشغيل..."
                start_standby "$REMAINING"
            fi
        elif [ "$MODE" = "INIT" ] || [ "$MODE" = "DEAD" ]; then
            echo "💤 في انتظار الستريمر..."
            kill_producer
            MODE="DEAD"
        fi
        sleep 10
    fi
done

set -u
mkdir -p /kaggle/working/vid && cd /kaggle/working/vid
if [ ! -d 3al ]; then git clone -q --depth 1 https://github.com/codesiddhant/3d-animator-lite 3al; fi
cd 3al/skills/3d-animator-lite
node -e "require('puppeteer-core');require.resolve('three')" 2>/dev/null || npm install --no-audit --no-fund > npm.log 2>&1
if ! ls chrome/*/chrome-linux*/chrome >/dev/null 2>&1; then npx -y @puppeteer/browsers install chrome@stable --path . > chrome.log 2>&1; fi
ls chrome/*/chrome-linux*/chrome || { echo CHROME_MISSING; tail -5 chrome.log 2>/dev/null; exit 1; }
CHROME_BIN=$(ls chrome/*/chrome-linux*/chrome 2>/dev/null | head -1)
if ldd "$CHROME_BIN" 2>/dev/null | grep -q 'not found'; then
  echo DEPS_MISSING; apt-get update -qq >/dev/null 2>&1 || true
  DEPS="libasound2 libatk-bridge2.0-0 libatk1.0-0 libatspi2.0-0 libcairo2 libcups2 libdbus-1-3 libdrm2 libgbm1 libglib2.0-0 libnspr4 libnss3 libpango-1.0-0 libpangocairo-1.0-0 libx11-xcb1 libxcomposite1 libxdamage1 libxfixes3 libxkbcommon0 libxrandr2 libxshmfence1"
  for b in $DEPS; do
    apt-get install -y -qq --no-install-recommends "$b" >/dev/null 2>&1 || apt-get install -y -qq --no-install-recommends "$b-t64" >/dev/null 2>&1 || true
  done
  echo "STILL MISSING:"; ldd "$CHROME_BIN" 2>/dev/null | grep 'not found' || echo NONE
else
  echo DEPS_OK
fi
echo SETUP_OK
node render.mjs --stills=0,4,7.9 --size=960x540 --n=1 examples/lanterns > probe.log 2>&1
tail -4 probe.log
python3 - <<'PY'
import re
t=[float(x) for x in re.findall(r'(\d+\.\d)\s*s', open('probe.log').read())]
P=sorted(t)[len(t)//2] if t else 60.0
print('probe:',t,'median',P)
frames=8*8*15; B=9.5*3600
plan=None
for size,n,mult in [('960x540',4,4.0),('960x540',2,2.0),('640x360',4,1.0),('640x360',2,0.5),('640x360',1,0.25)]:
    cost=mult*P*frames
    if cost<=B:
        plan=(size,n); print('PICK',size,'n=%d est %.1fh'%(n,cost/3600)); break
if not plan:
    plan=('640x360',1); print('fallback 640x360 n=1')
open('plan.txt','w').write('%s %d 15'%plan)
PY
read SIZE N FPS < plan.txt
echo "PLAN size=$SIZE n=$N fps=$FPS"
python3 - <<'PY'
import re
s=open('render.mjs').read()
s=s.replace('N = Number(args.n || 16);','N = Number(args.n || 16),\n  FPS = Number(args.fps || 30);',1)
s=s.replace('total = Math.round(seconds * 30)','total = Math.round(seconds * FPS)',1)
s=s.replace('await draw(i / 30, name(i));','await draw(i / FPS, name(i));',1)
s=re.sub(r"('-framerate',\s*\n\s*)'30'",r"\1String(FPS)",s,count=1)
ok=('args.fps' in s) and ('seconds * FPS' in s) and ('i / FPS' in s) and ('String(FPS)' in s)
open('render.mjs','w').write(s)
print('fps patch ok' if ok else 'FPS PATCH FAILED')
PY
r=0; > list.txt
shot () { r=$((r+1)); d="r$r"; echo "=== SHOT $r: $* ==="
  if node render.mjs --video --n="$N" --size="$SIZE" --fps="$FPS" "$@" --out="$d" > "log_$r.txt" 2>&1 && [ -s "$d/test.mp4" ]; then
    echo "file '$PWD/$d/test.mp4'" >> list.txt; tail -2 "log_$r.txt"
  else echo "SHOT $r FAILED:"; tail -4 "log_$r.txt"; fi }
shot examples/lanterns
shot examples/paper-boat
shot examples/lighthouse
shot examples/red-umbrella
shot examples/lanterns --q=cam=0_1.1_-1.8_0_5.5_-25_55
shot examples/lighthouse --q=cam=28_9_18_36_24_-132_60
shot examples/paper-boat --q=cam=150_1.1_5_4_12
shot examples/lanterns --q=cam=0_0.8_2_-10_8_-60_50
echo "clips ok: $(wc -l < list.txt)/8"
if [ "$(wc -l < list.txt)" -ge 2 ]; then
FADES="fade=t=in:st=0:d=0.6,fade=t=out:st=7.5:d=0.5,fade=t=in:st=8:d=0.5,fade=t=out:st=15.5:d=0.5,fade=t=in:st=16:d=0.5,fade=t=out:st=23.5:d=0.5,fade=t=in:st=24:d=0.5,fade=t=out:st=31.5:d=0.5,fade=t=in:st=32:d=0.5,fade=t=out:st=39.5:d=0.5,fade=t=in:st=40:d=0.5,fade=t=out:st=47.5:d=0.5,fade=t=in:st=48:d=0.5,fade=t=out:st=55.5:d=0.5,fade=t=out:st=59:d=1"
ffmpeg -y -v error -f concat -safe 0 -i list.txt -vf "scale=out_color_matrix=bt709:out_range=tv,$FADES" -c:v libx264 -preset medium -crf 18 -pix_fmt yuv420p -r "$FPS" -color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart final_silent.mp4
ffmpeg -y -v error -f lavfi -i "anoisesrc=color=brown:amplitude=0.6:seed=7" -f lavfi -i "sine=frequency=52:sample_rate=44100" -filter_complex "[0:a]lowpass=f=280,highpass=f=55,volume=0.22,tremolo=f=0.08:d=0.5[a0];[1:a]volume=0.05[a1];[a0][a1]amix=inputs=2:duration=first,afade=t=in:d=2.5,afade=t=out:st=56:d=4[a]" -map "[a]" -t 60 ambient.wav
ffmpeg -y -v error -i final_silent.mp4 -i ambient.wav -c:v copy -c:a aac -b:a 160k -shortest final.mp4
cp -f final.mp4 /kaggle/working/viksit3d_1min.mp4 && echo FINAL_COPIED
ls -la /kaggle/working/*.mp4
fi
echo ALL_DONE

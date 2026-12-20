#!/usr/bin/bash
# Generates original 3840x2160 wallpapers with ImageMagick. Usage: gen.sh OUTDIR
set -euo pipefail
OUT="$1"; W=3840; H=2160; w=960; h=540
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
# stars LAYER COUNT SEED -> transparent full-res layer with crisp stars
stars() {
    awk -v n="$2" -v s="$3" -v W=$W -v H=$H 'BEGIN{srand(s); for(i=0;i<n;i++){x=int(rand()*W); y=int(rand()*H*0.75); r=(rand()<0.93)?1:2; a=0.35+rand()*0.65; printf "fill rgba(255,255,255,%.2f) circle %d,%d %d,%d\n",a,x,y,x+r,y}}' > "$T/stars.mvg"
    magick -size ${W}x${H} xc:none -draw "@$T/stars.mvg" "$1"
}
grain() { magick "$1" -seed 7 -attenuate 0.12 +noise Gaussian "$1"; }
finish() { magick "$1" -quality 92 -sampling-factor 4:2:0 -strip "$OUT/$2"; echo "made $2"; }
up() { magick "$1" -filter Lanczos -resize ${W}x${H}! "$2"; }

# 1. Aurora — green/violet curtains over a deep night sky
magick -size ${w}x${h} gradient:'#040814'-'#0b1530' \
  -fill '#19e3a0' -draw "ellipse 300,170 260,40 0,360" -fill '#7b5cff' -draw "ellipse 620,140 280,45 0,360" \
  -fill '#2fd4ff' -draw "ellipse 470,230 200,30 0,360" -blur 0x55 \
  -fill '#03060f' -draw "polygon 0,540 0,430 120,380 230,420 360,350 480,410 610,360 760,420 960,370 960,540" "$T/a.png"
up "$T/a.png" "$T/A.png"; stars "$T/s.png" 1400 11; magick "$T/A.png" "$T/s.png" -compose screen -composite "$T/A.png"; grain "$T/A.png"; finish "$T/A.png" aether-aurora.jpg

# 2. Violet mesh — soft colour blobs (the AetherOS palette)
magick -size ${w}x${h} xc:'#0d0a1f' \
  -fill '#7b5cff' -draw "circle 220,150 220,400" -fill '#ff4fa3' -draw "circle 760,120 760,330" \
  -fill '#22c7ff' -draw "circle 640,480 640,690" -fill '#3a1f8f' -draw "circle 120,520 120,700" -blur 0x90 "$T/b.png"
up "$T/b.png" "$T/B.png"; grain "$T/B.png"; finish "$T/B.png" aether-violet-mesh.jpg

# 3. Night mountains — layered ridges in fog, with stars
python3 -I - "$T/m.mvg" <<'PY'
import math, random, sys
random.seed(4); W,H=3840,2160
cols=['#1b2350','#151b40','#101431','#0a0d22','#05070f']
out=[]
for i,c in enumerate(cols):
    base=H*(0.50+i*0.09); pts=[]; amp=260-i*30
    ph=[random.random()*6 for _ in range(3)]
    for x in range(0,W+40,40):
        y=base-amp*(0.55*math.sin(x/700+ph[0])+0.3*math.sin(x/260+ph[1])+0.15*math.sin(x/90+ph[2]))
        pts.append(f"{x},{y:.0f}")
    out.append(f"fill '{c}' polygon 0,{H} "+" ".join(pts)+f" {W},{H}")
open(sys.argv[1],'w').write("\n".join(out))
PY
magick -size ${W}x${H} gradient:'#0c1033'-'#4a3a8c' "$T/M.png"
stars "$T/s.png" 1800 23; magick "$T/M.png" "$T/s.png" -compose screen -composite -fill '#ffe9c2' -draw "circle 2900,520 2900,600" "$T/M.png"
magick "$T/M.png" \( "$T/M.png" -fill '#ffe9c2' -colorize 100 -alpha set -channel A -evaluate set 0 +channel -fill '#ffe9c2' -draw "circle 2900,520 2900,760" -blur 0x120 \) -compose screen -composite -draw "@$T/m.mvg" "$T/M.png"
grain "$T/M.png"; finish "$T/M.png" aether-night-ridges.jpg

# 4. Retrowave — striped sun over a neon horizon
magick -size ${w}x${h} gradient:'#120526'-'#ff3d8b' -crop ${w}x330+0+0 +repage -gravity north -extent ${w}x${h} -background '#0a0218' -flatten "$T/r.png"
magick "$T/r.png" \( -size 300x300 gradient:'#ffe14d'-'#ff3d8b' -alpha set \( -size 300x300 xc:black -fill white -draw "circle 150,150 150,0" \) -alpha off -compose copyopacity -composite \) -geometry +330+60 -compose over -composite "$T/r.png"
for i in 0 1 2 3 4 5; do y=$((250+i*14)); hh=$((2+i)); magick "$T/r.png" -fill '#120526' -draw "rectangle 320,$y 640,$((y+hh))" "$T/r.png"; done
up "$T/r.png" "$T/R.png"
python3 -I - "$T/g.mvg" <<'PY'
import sys
W,H=3840,2160; hz=1320; out=["stroke '#ff4fd8' stroke-width 3 fill none"]
for i in range(-30,31):
    out.append(f"line {W/2+i*40},{hz} {W/2+i*420},{H}")
y=hz; d=18
while y<H: out.append(f"line 0,{y:.0f} {W},{y:.0f}"); y+=d; d*=1.22
open(sys.argv[1],'w').write("\n".join(out))
PY
magick "$T/R.png" -fill '#0a0218' -draw "rectangle 0,1320 $W,$H" -draw "@$T/g.mvg" \( +clone -blur 0x8 \) -compose screen -composite "$T/R.png"
stars "$T/s.png" 700 31; magick "$T/R.png" "$T/s.png" -compose screen -composite "$T/R.png"; grain "$T/R.png"; finish "$T/R.png" aether-retrowave.jpg

# 5. Nebula — soft coloured clouds with stars
magick -size ${w}x${h} -seed 42 plasma:fractal -blur 0x24 -colorspace gray -auto-level -evaluate pow 1.6 \
  \( -size 1x256 gradient:'#04020c'-'#120a2e' -size 1x256 gradient:'#120a2e'-'#4a2391' -append -size 1x256 gradient:'#4a2391'-'#c0418f' -append -size 1x256 gradient:'#c0418f'-'#f3a6d0' -append \) -clut "$T/n.png"
up "$T/n.png" "$T/N.png"; stars "$T/s.png" 2600 47; magick "$T/N.png" "$T/s.png" -compose screen -composite "$T/N.png"; grain "$T/N.png"; finish "$T/N.png" aether-nebula.jpg

# 6. Ocean waves — layered teal swells at dusk
python3 -I - "$T/o.mvg" <<'PY'
import math, sys
W,H=3840,2160; cols=['#1f5f8b','#1a4f78','#154064','#0f3150','#0a223b','#06162a']
out=[]
for i,c in enumerate(cols):
    base=H*(0.55+i*0.08); pts=[]
    for x in range(0,W+30,30):
        y=base+50*math.sin(x/(380-i*30)+i*1.7)+22*math.sin(x/150+i)
        pts.append(f"{x},{y:.0f}")
    out.append(f"fill '{c}' polygon 0,{H} "+" ".join(pts)+f" {W},{H}")
open(sys.argv[1],'w').write("\n".join(out))
PY
magick -size ${W}x${H} gradient:'#ffb38a'-'#3a6ea5' -rotate 180 -draw "@$T/o.mvg" "$T/O.png"; grain "$T/O.png"; finish "$T/O.png" aether-ocean-dusk.jpg

# 7. Frosted glass — light pastel blobs (for light themes)
magick -size ${w}x${h} xc:'#e9ecf8' \
  -fill '#9c86ff' -draw "circle 240,170 240,360" -fill '#6fd3ff' -draw "circle 730,390 730,560" \
  -fill '#ff9fcf' -draw "circle 820,100 820,230" -fill '#8fe8c4' -draw "circle 130,480 130,600" -blur 0x55 "$T/f.png"
up "$T/f.png" "$T/F.png"; grain "$T/F.png"; finish "$T/F.png" aether-frosted-glass.jpg

# 8. Emerald dunes — sunset sand waves in green-gold
python3 -I - "$T/d.mvg" <<'PY'
import math, sys
W,H=3840,2160; cols=['#3d6b4f','#2f5a42','#244a37','#1a3a2b','#112a1f']
out=[]
for i,c in enumerate(cols):
    base=H*(0.58+i*0.09); pts=[]
    for x in range(0,W+30,30):
        t=x/W; y=base-140*math.sin(t*math.pi*(1.2+i*0.35)+i)-40*math.sin(x/230+i*2)
        pts.append(f"{x},{y:.0f}")
    out.append(f"fill '{c}' polygon 0,{H} "+" ".join(pts)+f" {W},{H}")
open(sys.argv[1],'w').write("\n".join(out))
PY
magick -size ${W}x${H} gradient:'#0f2a22'-'#f2c46d' -rotate 180 "$T/D.png"
magick "$T/D.png" \( -size ${W}x${H} xc:none -fill '#fff1c9' -draw "circle 1900,1180 1900,1330" -blur 0x60 \) -compose screen -composite -draw "@$T/d.mvg" "$T/D.png"
grain "$T/D.png"; finish "$T/D.png" aether-emerald-dunes.jpg

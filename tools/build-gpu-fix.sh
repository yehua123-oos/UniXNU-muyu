#!/bin/bash
# One GPU-plugin round: rebuild the Adreno Metal plugin, pack it as an addon, mint the owner trust cache that carries its
# CDHashes, rebuild the payload with both, and pack that payload into a vendor_boot.
#
# Why a script rather than a paste of the five commands: every step feeds the next through a hash, and a shell that splits
# strings differently (zsh does not word-split an unquoted expansion) silently merges two CDHashes into one broken module.
# The hashes are read out of trust.json here and passed as three separate arguments.
#
# Usage: tools/build-gpu-fix.sh fix233 [kernelcache]
set -eu
W=/Users/diannao/pad7pro-xnu
cd "$W"
TAG=${1:?usage: build-gpu-fix.sh TAG [kernelcache]}
CACHE=${2:-UniXNU/out/ipsw/21H461/kernelcache.decompressed}
BASE=${BASE:-fw/vendor_boot_gpu_fix213-novn.img}
ADDON=fw/gpuaddon-$TAG.bin
TRUST=fw/trust-21H461/owner-trust-17-$TAG.bundle
OUT=fw/vendor_boot_gpu_$TAG.img

say() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }

say "== plugin ($TAG)"
python3 UniXNU/scripts/build-adreno-metal-plugin.py --target ios --no-replay | tail -3

say "== addon"
python3 UniXNU/scripts/make-gpu-addon.py --publish "$ADDON" | tail -1

say "== trust"
read -r H1 H2 H3 < <(python3 -c "import json;d=json.load(open('UniXNU/build/adreno-metal-plugin/trust.json'));print(d['cdhash'],d['daemon_cdhash'],d['turnip_cdhash'])")
python3 UniXNU/scripts/trust-append-module.py fw/trust-21H461/21H461-original-trust.bundle "$TRUST" "$H1" "$H2" "$H3"

say "== payload"
python3 UniXNU/unixnu build payload -D "$W/UniXNU-muyu-17" --kernelcache "$CACHE" \
    --owner-trust-cache "$TRUST" --gpu-addon "$ADDON" --data-ramdisk fw/data-seed-4764.dbr \
    --unique-chip-id 0000000000000001 \
    --kernel-arg sheng-gpu-addon=1 --kernel-arg sheng-tum=swCD \
    --kernel-arg sheng-staged-apps=1 --kernel-arg sheng-lite=1 | tail -2

say "== vendor_boot"
python3 UniXNU/out/muyu/tree/scripts/patch-vendor-boot.py --base "$BASE" \
    --payload UniXNU/out/muyu/payload/payload.img --output "$OUT" | tail -1

python3 - "$OUT" <<'PY'
import hashlib, json, sys
image = sys.argv[1]
data = json.load(open('UniXNU/out/muyu/payload/payload.json'))
digest = hashlib.sha256(open(image, 'rb').read()).hexdigest()
print("addon %s trust %s" % (data['gpu_addon_sha256'][:12], data['trust_cache_sha256'][:12]))
print("%s %d bytes sha256 %s" % (image, len(open(image, 'rb').read()), digest))
PY

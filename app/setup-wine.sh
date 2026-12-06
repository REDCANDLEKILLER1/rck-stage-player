#!/bin/bash
# One-time host setup so electron-builder can produce the NSIS installer on this
# Linux box: electron-builder runs the 32-bit NSIS stub under wine to generate
# the uninstaller, so a working 32-bit wine is required.
# Idempotent. Works around this image's multiarch version skews:
#  - several amd64 libs lag the repo point-release the i386 packages are built against
#  - a few amd64 libs are custom "+hatch" builds whose version strings the stock
#    i386 packages can never match (Multi-Arch: same requires identical versions),
#    so those i386 debs are repacked locally with the amd64 version string.
set -e
export DEBIAN_FRONTEND=noninteractive
WORK="$HOME/workspace/rck-stage-player/app/.wine-build"
mkdir -p "$WORK/debs"
cd "$WORK"

echo "== wine must be installed while i386 is ABSENT — with the architecture"
echo "   registered, apt tries to co-install the 32-bit side and the resolver"
echo "   breaks on this image's multiarch version skews. Remove it if present"
echo "   (only possible while no i386 packages are installed yet)."
if dpkg --print-foreign-architectures | grep -qx i386; then
  if ! dpkg-query -W -f='${db:Status-Abbrev} ${Architecture}\n' 2>/dev/null | grep -q '^ii.*i386'; then
    dpkg --remove-architecture i386 || true
  fi
fi
apt-get update -qq

echo "== wine (amd64 side: /usr/bin/wine, wine64)"
command -v wine >/dev/null || apt-get install -y wine

echo "== add i386 architecture"
dpkg --print-foreign-architectures | grep -qx i386 || dpkg --add-architecture i386
apt-get update -qq

echo "== bring skewed amd64 libs up to the repo versions the i386 side uses"
apt-get install -y -qq libasound2t64 libblkid1 libexpat1 libgssapi-krb5-2 libicu74 \
  libk5crypto3 libkrb5-3 libkrb5support0 libmount1 libnghttp2-14 libsasl2-2 \
  libsasl2-modules-db libsndfile1 libssl3t64 libtiff6

echo "== compute the wine32 i386 dependency closure"
apt-cache depends --recurse --no-recommends --no-suggests --no-conflicts \
  --no-breaks --no-replaces --no-enhances wine32:i386 libwine:i386 2>/dev/null \
  | grep -oE '^[a-zA-Z0-9][a-zA-Z0-9+._-]+:i386' | sort -u | sed 's/:i386//' > closure.txt
echo "xfonts-encodings" >> closure.txt
sort -u closure.txt -o closure.txt
wc -l closure.txt

echo "== download the i386 debs"
cd debs
while read -r p; do
  [ -n "$(ls ${p}_*_i386.deb ${p}_*_all.deb 2>/dev/null)" ] || apt-get download "$p:i386" >/dev/null 2>&1 || echo "DOWNLOAD-FAILED: $p"
done < ../closure.txt

echo "== repack i386 debs whose amd64 twin carries a different version (M-A: same)"
for d in *_i386.deb; do
  pkg=$(dpkg-deb -f "$d" Package)
  amd64ver=$(dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null || true)
  debver=$(dpkg-deb -f "$d" Version)
  if [ -n "$amd64ver" ] && [ "$amd64ver" != "$debver" ]; then
    echo "repack $pkg: $debver -> $amd64ver"
    rm -rf rx && mkdir rx && dpkg-deb -R "$d" rx
    sed -i "s/^Version:.*/Version: $amd64ver/" rx/DEBIAN/control
    rm -rf rx/usr/share/doc
    dpkg-deb -b rx "${pkg}_repack_i386.deb" >/dev/null
    rm "$d"
  fi
done

echo "== install the whole i386 set in one dpkg transaction"
dpkg -i --force-depends ./*.deb > dpkg.log 2>&1 || true
dpkg --configure -a
cd ..
apt-get download xfonts-encodings >/dev/null 2>&1 && dpkg -i xfonts-encodings_*.deb 2>/dev/null || true
dpkg --configure -a

echo "== verify"
ls /usr/lib/wine/wine /usr/lib/wine/wineserver32
apt-get check 2>&1 | tail -1
echo "WINE_SETUP_OK"

#!/usr/bin/env bash
# o.app'i derler ve paketler. `--install` ile /Applications'a kurar ve başlatır.
set -euo pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

echo "=== [1/4] Derleniyor (release) ==="
swift build -c release --arch arm64

echo "=== [2/4] Paketleniyor: build/o.app ==="
APP="build/o.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/arm64-apple-macosx/release/o" "$APP/Contents/MacOS/o"
cp "Resources/Info.plist" "$APP/Contents/Info.plist"
cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
strip -x "$APP/Contents/MacOS/o"

echo "=== [3/4] İmzalanıyor (ad-hoc) ==="
codesign --force --sign - --timestamp=none "$APP"

if [[ "${1:-}" == "--install" ]]; then
    echo "=== [4/4] Kuruluyor: /Applications/o.app ==="
    osascript -e 'tell application id "com.family-o.hub" to quit' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq o || break; sleep 0.3; done
    pkill -x o >/dev/null 2>&1 || true
    if [[ -d /Applications/o.app ]]; then trash /Applications/o.app; fi
    ditto "$APP" /Applications/o.app
    open /Applications/o.app
    echo "Kuruldu ve başlatıldı."
else
    echo "Tamamlandı: $APP  (kurmak için: Scripts/build_app.sh --install)"
fi

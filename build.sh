#!/bin/zsh
# Derler, paketler ve /Applications'a kurar. "--no-install <yol>" verilirse kurmaz.
# Masaüstündeki xattr'lar codesign'ı bozduğu için paket önce geçici klasörde hazırlanır.
set -e
HERE="${0:A:h}"
APP_NAME="Uyanık"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/$APP_NAME.app"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14 \
  "$HERE"/Sources/*.swift -o "$APP/Contents/MacOS/uyanik"
cp "$HERE/Info.plist" "$APP/Contents/Info.plist"

swiftc -swift-version 5 "$HERE/icon.swift" -o "$WORK/icon"
"$WORK/icon" "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

xattr -cr "$APP"
# Sabit kimlik: giriş öğesi ve bildirim izni her derlemede sıfırlanmasın
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --sign "${ID:--}" --timestamp=none "$APP" || codesign --force --sign - "$APP"

if [[ "$1" == "--no-install" ]]; then
  [[ -n "$2" ]] || { echo "Kullanım: $0 --no-install <yol>" >&2; exit 1; }
  mkdir -p "${2:h}"
  rm -rf "$2"
  ditto "$APP" "$2"
else
  # Çalışan sürüm kapatılmadan yerine yazılmasın
  osascript -e 'tell application id "com.serkanyuregir.uyanik" to quit' 2>/dev/null || true
  sleep 0.5
  pkill -x uyanik 2>/dev/null && sleep 0.5 || true
  rm -rf "/Applications/$APP_NAME.app"
  ditto "$APP" "/Applications/$APP_NAME.app"
  # Finder ve Dock yeni simgeyi hemen görsün
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/$APP_NAME.app"
  echo "Kuruldu: /Applications/$APP_NAME.app"
fi

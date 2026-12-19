#!/bin/zsh
# Dağıtım için dist/DynamicNotchly-<sürüm>.dmg dosyasını oluşturur.
# Açılan pencerede uygulama solda, Uygulamalar klasörü sağdadır; sürükleyip bırakmak yeter.
# Kullanım: ./scripts/make-dmg.sh   (önce ./build.sh çalıştırılır)
set -euo pipefail
cd "${0:A:h}/.."

./build.sh
APP=DynamicNotchly.app
NAME=DynamicNotchly
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
OUT=dist/$NAME-$VERSION.dmg

# Pencere ölçüleri: 128 pt simgeler, aralarında tek bir okun sığacağı kadar boşluk.
ICON=128
WIDTH=440
HEIGHT=240
LEFT_X=110
RIGHT_X=330
ICON_Y=105

# Aynı adlı bir disk takılıysa yenisi "DynamicNotchly 1" olur ve Finder pencere ayarlarını yazamaz.
if [[ -d /Volumes/$NAME ]]; then
    echo "Önce takılı olan \"$NAME\" diskini çıkar (ör. eski bir DMG): hdiutil detach \"/Volumes/$NAME\"" >&2
    exit 1
fi

work=$(mktemp -d)
mount=""
cleanup() {
    [[ -n $mount ]] && hdiutil detach "$mount" -quiet -force 2>/dev/null || true
    rm -rf "$work"
}
trap cleanup EXIT

stage=$work/stage
mkdir -p "$stage"
cp -R "$APP" "$stage/"
ln -s /Applications "$stage/Applications"

hdiutil create -quiet -srcfolder "$stage" -volname "$NAME" -fs HFS+ -format UDRW -ov "$work/rw.dmg"
mount=$(hdiutil attach "$work/rw.dmg" -readwrite -noverify -noautoopen -nobrowse | awk -F'\t' '/\/Volumes\//{print $NF}')
[[ -n $mount ]] || { echo "DMG bağlanamadı" >&2; exit 1; }

# Finder pencere ayarlarını DMG'nin içindeki .DS_Store dosyasına yazar.
osascript <<EOF
tell application "Finder"
    set theDisk to POSIX file "$mount" as alias
    open theDisk
    delay 1 -- Finder pencereyi açmadan ayarları yazamaz
    set win to container window of theDisk
    set current view of win to icon view
    set toolbar visible of win to false
    set statusbar visible of win to false
    set sidebar width of win to 0
    set bounds of win to {200, 120, 200 + $WIDTH, 120 + $HEIGHT}
    set opts to icon view options of win
    set arrangement of opts to not arranged
    set icon size of opts to $ICON
    set text size of opts to 13
    set label position of opts to bottom
    set shows item info of opts to false
    set shows icon preview of opts to true
    set position of item "$APP" of win to {$LEFT_X, $ICON_Y}
    set position of item "Applications" of win to {$RIGHT_X, $ICON_Y}
    update theDisk without registering applications
    delay 1
    close win
end tell
EOF

# Finder'ın .DS_Store'u diske yazmasını bekle.
for _ in {1..20}; do [[ -f $mount/.DS_Store ]] && break; sleep 0.5; done
[[ -f $mount/.DS_Store ]] || { echo "Finder pencere ayarlarını yazmadı" >&2; exit 1; }
# Diskin simgesi, uygulamanın simgesi olsun. Finder ayarlarından sonra eklenir: `-srcfolder` gizli
# dosyaları almıyor, Finder da pencere ayarlarını yazarken önceden konan simgeyi siliyor.
cp Resources/AppIcon.icns "$mount/.VolumeIcon.icns"
SetFile -a C "$mount"
rm -rf "$mount/.fseventsd" "$mount/.Trashes"
sync
hdiutil detach "$mount" -quiet
mount=""

mkdir -p dist
hdiutil convert -quiet "$work/rw.dmg" -format UDZO -imagekey zlib-level=9 -ov -o "$OUT"
echo "Hazır: $OUT"

#!/bin/zsh
# DynamicNotchly.app dosyasını bu klasörde oluşturur.
set -euo pipefail
cd "${0:A:h}"
APP=DynamicNotchly.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
env -u SDKROOT xcrun --sdk macosx swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
    Sources/*.swift -o "$APP/Contents/MacOS/DynamicNotchly"
# YouTube ve tarayıcılarda çalanı okuyan köprü (bkz. Bridge/MediaBridge.m).
xcrun --sdk macosx clang -O2 -dynamiclib -fobjc-arc -framework Foundation -mmacosx-version-min=14.0 \
    Bridge/MediaBridge.m -o "$APP/Contents/Resources/MediaBridge.dylib"
cp Bridge/media-bridge.pl "$APP/Contents/Resources/"

# İmza
# Geçici imzada (`--sign -`) macOS izinleri ikili dosyanın özetine bağlar; her derlemede
# Spotify ve Music izni yeniden sorulur. Bu makineye özel, kalıcı bir sertifikayla imzalanınca
# izinler sertifikaya bağlanır ve derlemeler arasında korunur.
# Sertifika yalnızca bu Mac'te, ayrı bir anahtar zincirinde durur; Apple'a ya da depoya gitmez.
IDENTITY="DynamicNotchly Local Signing"
KEYCHAIN=~/Library/Keychains/DynamicNotchly-Signing.keychain-db
KEYCHAIN_PASSWORD=dynamicnotchly  # yalnızca bu yerel imza anahtarını korur

make_identity() {
    local tmp
    tmp=$(mktemp -d)
    cat > "$tmp/cert.cnf" <<EOF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$IDENTITY
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
EOF
    # Sistemdeki LibreSSL: Homebrew'un OpenSSL 3+ sürümünün PKCS12 biçimini `security` okuyamıyor.
    # `if` içinde `set -e` çalışmadığı için adımlar `&&` ile bağlıdır.
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$tmp/cert.cnf" \
        -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null &&
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
        -out "$tmp/id.p12" -passout pass:"$KEYCHAIN_PASSWORD" &&
    security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN" &&
    security set-keychain-settings "$KEYCHAIN" &&  # kendiliğinden kilitlenmesin
    security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN" &&
    security import "$tmp/id.p12" -k "$KEYCHAIN" -P "$KEYCHAIN_PASSWORD" -T /usr/bin/codesign >/dev/null &&
    # codesign anahtarı her seferinde parola sormadan kullanabilsin.
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
    local result=$?
    rm -rf "$tmp"
    if (( result )); then
        # Yarım kalan anahtar zinciri bir sonraki derlemede yeniden denensin.
        security delete-keychain "$KEYCHAIN" 2>/dev/null || rm -f "$KEYCHAIN"
        return 1
    fi
    echo "Yerel imza sertifikası oluşturuldu: $KEYCHAIN"
}

sign_with_identity() {
    # `if` içinde `set -e` çalışmaz; her adım açıkça denetlenir.
    if [[ ! -f $KEYCHAIN ]]; then make_identity || return 1; fi
    security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN" || return 1
    # codesign kimliği yalnızca arama listesindeki anahtar zincirlerinde bulur. Liste imza
    # süresince genişletilir, sonra (hata olsa bile) eski hâline döner.
    local -a original
    original=(${(f)"$(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')"})
    (( ${#original} )) || return 1
    security list-keychains -d user -s "${original[@]}" "$KEYCHAIN" || return 1
    codesign --force --sign "$IDENTITY" "$APP"
    local result=$?
    security list-keychains -d user -s "${original[@]}"
    return $result
}

if ! sign_with_identity; then
    echo "Uyarı: yerel sertifikayla imzalanamadı, geçici imza kullanılıyor." >&2
    echo "       Bu derlemede Spotify ve Music izni yeniden sorulabilir." >&2
    codesign --force --sign - "$APP"
fi
echo "Hazır: $APP"

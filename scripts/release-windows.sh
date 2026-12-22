#!/usr/bin/env bash
# أوامر الإصدار (ملف ٣ §7.4) — نسخة سطح المكتب لويندوز.
# الاستخدام: VERSION=1.2.0 BUILD=12 ./scripts/release-windows.sh
set -euo pipefail

VERSION="${VERSION:?set VERSION, e.g. 1.2.0}"
BUILD="${BUILD:?set BUILD, e.g. 12}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SETUP="FahemtSetup-${VERSION}.exe"
PUBKEY_FILE="${PUBKEY_FILE:-fahemt-updates.pub.b64}"
KEY_FILE="${UPDATE_ED25519_KEY_FILE:-fahemt-updates.pem}"

cd "$ROOT"

# 1) bump the version
#    pubspec.yaml: version: 1.2.0+12
python3 - "$VERSION" "$BUILD" <<'PY'
import re, sys
version, build = sys.argv[1], sys.argv[2]
p = 'pubspec.yaml'
s = open(p, encoding='utf-8').read()
s = re.sub(r'(?m)^version:\s*\S+\s*$', f'version: {version}+{build}', s)
open(p, 'w', encoding='utf-8').write(s)
print(f'pubspec.yaml version -> {version}+{build}')
PY

# 2) build — المفتاح العام بيتزرع وقت البناء (§7.2)
flutter build windows --release --dart-define=UPDATE_PUBKEY="$(cat "$PUBKEY_FILE")"

# 3) package
iscc installer.iss

# 4) optional code signing (reduces the SmartScreen warning)
if [[ -n "${SIGN_CERT:-}" ]]; then
  signtool sign /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 "Output/${SETUP}"
fi

# 5) required: EdDSA signature for the update
openssl pkeyutl -sign -inkey "$KEY_FILE" -rawin \
  -in "Output/${SETUP}" -out "Output/FahemtSetup-${VERSION}.sig"
SIG="$(base64 -w0 "Output/FahemtSetup-${VERSION}.sig")"
SIZE="$(stat -c%s "Output/${SETUP}")"

# 6) write appcast.xml with SIG and SIZE above
cat > dist/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Fahemt Desktop</title>
    <item>
      <title>Fahemt Desktop ${VERSION}</title>
      <pubDate>$(date -R)</pubDate>
      <enclosure
        url="https://dl.fahemt.online/desktop/${SETUP}"
        sparkle:version="${VERSION}"
        sparkle:shortVersionString="${VERSION}"
        sparkle:edSignature="${SIG}"
        length="${SIZE}"
        type="application/octet-stream" />
    </item>
  </channel>
</rss>
XML

# 7) publish
rclone copy "Output/${SETUP}" r2:fahemt-desktop/
rclone copy dist/appcast.xml r2:fahemt-desktop/

# 8) verify the publish
curl -s https://dl.fahemt.online/desktop/appcast.xml | head -20

# بعد النشر، اختبار إجباري (§7.4): شغّل الإصدار القديم، اتأكد إنه شاف التحديث،
# ونزّله، وتحقق من التوقيع، وثبّت، وأعاد التشغيل لوحده.

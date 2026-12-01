#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TAG=${1:?Release tag required}
[[ "$TAG" =~ ^build-[0-9a-f]{7}$ ]] || exit 1
bash scripts/fetch-sparkle-tools.sh
mkdir -p .build/appcast
cp FaceTouch.app.zip .build/appcast/FaceTouch.app.zip
printf '%s' "${SPARKLE_PRIVATE_KEY:?Missing update signing key}" | \
    .build/sparkle-2.10.1/bin/generate_appcast --ed-key-file - \
        --download-url-prefix "https://github.com/sberan/facetouch/releases/download/$TAG/" \
        --link "https://github.com/sberan/facetouch/releases/tag/$TAG" \
        --maximum-deltas 0 -o "$PWD/appcast.xml" .build/appcast
SIGNATURE=$(python3 - <<'PY'
import xml.etree.ElementTree as ET
root = ET.parse('appcast.xml').getroot()
enclosure = root.find('./channel/item/enclosure')
assert enclosure is not None
print(enclosure.attrib['{http://www.andymatuschak.org/xml-namespaces/sparkle}edSignature'])
PY
)
printf '%s' "$SPARKLE_PRIVATE_KEY" | .build/sparkle-2.10.1/bin/sign_update --ed-key-file - --verify FaceTouch.app.zip "$SIGNATURE"
printf '%s' "$SPARKLE_PRIVATE_KEY" | .build/sparkle-2.10.1/bin/sign_update --ed-key-file - --verify appcast.xml

#!/bin/bash
# Fetch the pinned image straight from the manufacturer's public Google Drive.
set -euo pipefail
cd "$(dirname "$0")/.."
file="Resources/fdpb_v908.bin.enc"
digest="4653b2064553932b17d2fa3a60f549330aba67ed4e66aa3a3835abc9c3ec8d33"
verify() {
    echo "$digest  $1" | shasum -a 256 -c -
}
if [[ -f "$file" ]]; then
    verify "$file" || { echo "Existing file failed verification. Check $file before continuing." >&2; exit 1; }
    exit 0
fi
tempfile=$(mktemp Resources/.download-XXXXXXXX)
trap 'rm -f "$tempfile"' EXIT
echo "Downloading AIT TOY Lightning 9.0.8 from Google Drive…"
if ! curl --proto '=https' --proto-redir '=https' --fail --location --silent --show-error \
    --connect-timeout 10 --max-time 60 --max-filesize 2000000 --retry 2 \
    'https://drive.usercontent.google.com/download?id=1OGDAufX54SkLFtFzFiaw-QQscCVrKVDR&export=download&confirm=t' \
    --output "$tempfile" || ! verify "$tempfile"; then
    echo "Couldn't verify the download. Place the original fdpb_v908.bin.enc in Resources/ and retry." >&2
    echo "https://drive.google.com/drive/folders/1EY2y024-QcXTzV-dgiPPsSxURgyLwPlv" >&2
    exit 1
fi
mv -n "$tempfile" "$file"
verify "$file"

#!/bin/sh
# Rebuild usbmtp.koplugin/mtp/bin/umtprd from source.
#
# Needs: patch, make, and an ARM cross compiler (Debian/Ubuntu: gcc-arm-linux-gnueabi).
# On Bazzite/Fedora Atomic, run it inside an Ubuntu toolbox/distrobox:
#   distrobox create -i ubuntu:24.04 -n kbuild && distrobox enter kbuild
#   sudo apt install -y patch make gcc-arm-linux-gnueabi libc6-dev-armel-cross
#   sh tools/build-umtprd.sh
set -eu

# Pinned source shipped with the plugin, also used by tests/run.sh.
SOURCE="uMTP-Responder-85a26f4.tar.gz"
SHA="bcc9eb0259cf3bb2a7fa7288016296c649bb6c7d2cf2a49043de6951cbb2f659"
CC="${CC:-arm-linux-gnueabi-gcc}"
# umtprd embeds __DATE__/__TIME__; pin them so builds are byte-for-byte reproducible.
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1793577600}"  # 2026-11-01 00:00 UTC
export TZ=UTC

REPO="$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)"
SRCDIR="${REPO}/usbmtp.koplugin/mtp/umtprd-source"
OUT="${REPO}/usbmtp.koplugin/mtp/bin/umtprd"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

command -v "${CC}" >/dev/null || { echo "missing cross compiler: ${CC}"; exit 1; }

(cd "${SRCDIR}" && echo "${SHA}  ${SOURCE}" | sha256sum -c -)
mkdir "${WORK}/umtp"
tar -xzf "${SRCDIR}/${SOURCE}" --strip-components=1 -C "${WORK}/umtp"
for p in "${SRCDIR}"/*.patch; do
    [ -e "${p}" ] || continue
    echo "applying $(basename "${p}")"
    (cd "${WORK}/umtp" && patch -p1 <"${p}")
done

make -C "${WORK}/umtp" CC="${CC}" \
    CFLAGS="-I./inc -Wall -O2 -march=armv7-a -mtune=cortex-a9" \
    LDFLAGS="-static -s -lpthread -lrt" -j"$(nproc 2>/dev/null || echo 2)"

mkdir -p "$(dirname "${OUT}")"
cp "${WORK}/umtp/umtprd" "${OUT}"
file "${OUT}" 2>/dev/null || true
echo "built ${OUT}"
# Anyone can check the shipped binary is this build: the hash must match the one in git.
sha256sum "${OUT}" 2>/dev/null || true

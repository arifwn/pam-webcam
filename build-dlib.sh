#!/usr/bin/env bash
# Build and install python-dlib from AUR without the CUDA variant.
# The AUR PKGBUILD builds a CUDA split package by default, which pulls in
# cuda and cudnn as makedepends. This flips _build_cuda to 0 before building.
#
# Run as your normal user (makepkg will ask for sudo to install).
set -euo pipefail

[[ $EUID -ne 0 ]] || { echo "error: run as a normal user, not root" >&2; exit 1; }

workdir=$(mktemp -d -t python-dlib-XXXXXX)
trap 'rm -rf "$workdir"' EXIT

git clone --depth 1 https://aur.archlinux.org/python-dlib.git "$workdir/python-dlib"
cd "$workdir/python-dlib"

grep -q '^_build_cuda=1$' PKGBUILD || {
	echo "error: PKGBUILD no longer has '_build_cuda=1', review it manually:" >&2
	echo "  $workdir/python-dlib/PKGBUILD" >&2
	trap - EXIT
	exit 1
}
sed -i 's/^_build_cuda=1$/_build_cuda=0/' PKGBUILD

if grep -nE "cuda|cudnn" PKGBUILD | grep -vE '_build_cuda|python-dlib-cuda|DLIB_USE_CUDA|\$\{_pkgname\}-\$\{pkgver\}-cuda'; then
	echo "note: remaining CUDA mentions above are only used when _build_cuda=1" >&2
fi

echo "== PKGBUILD after patch (review before continuing)"
cat PKGBUILD
read -rp "Build and install python-dlib (CPU only)? [y/N] " ans
[[ $ans == [yY] ]] || exit 1

makepkg -si

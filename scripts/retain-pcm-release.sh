#!/bin/bash
set -euo pipefail
arch=$1
[[ $(dpkg --print-architecture) == "$arch" ]]
version=$(dpkg-parsechangelog -S Version)
source=(build/rate-adjusting-pcm-ring-*.tar.gz)
[[ ${#source[@]} == 1 && -f ${source[0]} ]]
release=${source[0]#build/rate-adjusting-pcm-ring-}
release=${release%.tar.gz}
[[ $release =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[a-zA-Z0-9.]+)?$ ]]
lib="librate_adjusting_pcm_ring3.so.3.$release"
mkdir -p qualified abi3
cp "build/$lib" include/rate_adjusting_pcm_ring3/rate_adjusting_pcm_ring3.h build/rate_adjusting_pcm_ring3.pc abi3/
ln -s "$lib" abi3/librate_adjusting_pcm_ring3.so.3
ln -s librate_adjusting_pcm_ring3.so.3 abi3/librate_adjusting_pcm_ring3.so
tar -czf "qualified/rate-adjusting-pcm-ring-v$release-debian13-$arch.tar.gz" abi3
for pkg in librate-adjusting-pcm-ring3 librate-adjusting-pcm-ring3-dev; do
    deb="build/debian-source/${pkg}_${version}_${arch}.deb"
    sh "$(dirname "$0")/../tools/verify-debian-package.sh" "$deb" "$pkg" "$arch" eq "$version"
    cp "$deb" qualified/
done
if [[ $arch == amd64 ]]; then cp "${source[0]}" qualified/; fi
git rev-parse 'HEAD^{tree}' > qualified/source-tree
printf '%s\n' "$2" "$3" > qualified/samplerate-provider
(cd qualified && sha256sum -- * > ../pcm-checksums && mv ../pcm-checksums SHA256SUMS)

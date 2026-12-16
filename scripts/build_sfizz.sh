#!/bin/bash
# sfz 재생 엔진 sfizz(BSD-2)를 맥용 정적 라이브러리로 만들어 Vendor/sfizz.xcframework에 넣는다.
# 결과가 저장소에 들어 있으므로 sfizz 판을 바꿀 때만 다시 돌린다.
# 사용: scripts/build_sfizz.sh   (cmake 필요: 없으면 CMAKE=<경로>로 지정. Android SDK의 cmake도 됨)
set -euo pipefail
cd "$(dirname "$0")/.."
VER=1.2.3
SHA=a9339eac7620d7f0f6b44bdfe860680fab73e66efad4b5f15b21198dd9436822
CMAKE="${CMAKE:-$(command -v cmake || ls -d "$HOME"/Library/Android/sdk/cmake/*/bin/cmake | tail -1)}"
W=$(mktemp -d)
curl -sSL -o "$W/src.tar.gz" "https://github.com/sfztools/sfizz/releases/download/$VER/sfizz-$VER.tar.gz"
echo "$SHA  $W/src.tar.gz" | shasum -a 256 -c -
tar xzf "$W/src.tar.gz" -C "$W"
SRC="$W/sfizz-$VER"
# PROJECT_SYSTEM_PROCESSOR: "arm64"로 두면 sfizz가 32비트 ARM 옵션(-mfpu)을 붙여 실패함
"$CMAKE" -S "$SRC" -B "$W/build" -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DPROJECT_SYSTEM_PROCESSOR=aarch64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DSFIZZ_SHARED=OFF -DSFIZZ_JACK=OFF -DSFIZZ_RENDER=OFF -DENABLE_LTO=OFF \
  -DCMAKE_CXX_FLAGS="-Wno-missing-template-arg-list-after-template-kw" -DSFIZZ_GIT_SUBMODULE_CHECK=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5
"$CMAKE" --build "$W/build" -j8
# sfizz와 딸린 라이브러리(abseil 등)를 하나로 합침
find "$W/build" -name '*.a' -not -path '*/CMakeFiles/*' -print0 | xargs -0 xcrun libtool -static -no_warning_for_no_symbols -o "$W/libsfizz.a"
xcrun strip -S "$W/libsfizz.a"
mkdir -p "$W/include"
cp "$SRC/src/sfizz.h" "$SRC/src/sfizz_message.h" "$W/include/"
printf 'module CSfizz {\n  header "sfizz.h"\n  link "c++"\n  export *\n}\n' > "$W/include/module.modulemap"
rm -rf Vendor/sfizz.xcframework
xcodebuild -create-xcframework -library "$W/libsfizz.a" -headers "$W/include" -output Vendor/sfizz.xcframework
# 라이선스 고지: sfizz와 정적으로 합친 라이브러리들
{ echo "sfizz $VER — https://github.com/sfztools/sfizz"; cat "$SRC/LICENSE"
  find "$SRC/external" "$SRC/src/external" \( -iname 'LICENSE*' -o -iname 'COPYING*' \) -type f 2>/dev/null | sort | while read -r f; do
    printf '\n\n===== %s =====\n' "${f#$SRC/}"; cat "$f"; done; } > Vendor/sfizz-LICENSES.txt
echo "만듦: Vendor/sfizz.xcframework ($(du -sh Vendor/sfizz.xcframework | cut -f1))"

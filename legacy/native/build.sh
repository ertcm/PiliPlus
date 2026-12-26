#!/usr/bin/env bash
# Build only the decoder. The host needs Bash, make, a C compiler, xz, tar
# and sha256sum. See ../README.md for the two Android NDK versions.
set -euo pipefail
export LC_ALL=C
export PATH="/usr/bin:/bin:$PATH"
root=$(cd "$(dirname "$0")/.." && pwd)
work=$root/build/native
version=7.1.6
digest=d1406dea139dba8b99409d78222272fe25fe30cc5dad7e11c70874f45e4ed17f
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
NDK_28=${NDK_28:-$sdk/ndk/28.2.13676358}
NDK_17=${NDK_17:-$sdk/ndk/17.2.4988734}
jobs=${JOBS:-4}
msys=no
case "$(uname -s)" in
  Linux) host=linux-x86_64 ;;
  MINGW*|MSYS*) host=windows-x86_64; msys=yes ;;
  *) echo "Use Linux x86-64 or Git Bash for Windows." >&2; exit 1 ;;
esac
if [[ $msys == yes ]]; then
    NDK_28=$(cygpath -u "$NDK_28")
    NDK_17=$(cygpath -m "$NDK_17")
    # Use MSYS shell tools and ndk-make, including in non-interactive builds.
    export PATH="/usr/bin:/bin:$NDK_28/prebuilt/$host/bin:$PATH"
fi
export PATH="$NDK_28/toolchains/llvm/prebuilt/$host/bin:$PATH"
[[ -x $NDK_28/toolchains/llvm/prebuilt/$host/bin/clang ]] || {
    echo 'Set NDK_28 to Android NDK r28c.' >&2; exit 1; }
[[ -d $NDK_17/platforms/android-14/arch-arm/usr/lib ]] || {
    echo 'Set NDK_17 to r17c. Its API 14 headers and system stubs are required.' >&2; exit 1; }
if [[ "$NDK_17$NDK_28$root" =~ [[:space:]] ]]; then
    echo 'Use SDK and project paths without spaces for FFmpeg configure.' >&2; exit 1
fi
mkdir -p "$work"
cd "$work"
archive=${FFMPEG_ARCHIVE:-$work/ffmpeg-$version.tar.xz}
if [[ $msys == yes ]]; then archive=$(cygpath -u "$archive"); fi
if [[ ! -f "$archive" ]]; then
    curl -fL --retry 3 --proto '=https' "https://ffmpeg.org/releases/ffmpeg-$version.tar.xz" \
         -o "$archive.part"
    echo "$digest  $archive.part" | sha256sum -c -
    mv "$archive.part" "$archive"
fi
echo "$digest  $archive" | sha256sum -c -
src=ffmpeg-$version
if [[ ! -f "$src/.pili-$digest" ]]; then
    if [[ $msys == yes ]] && ! command -v xz >/dev/null; then
        "$(cygpath -u "$SYSTEMROOT")/System32/tar.exe" -xf "$(cygpath -m "$archive")"
    else
        tar -xJf "$archive"
    fi
    touch "$src/.pili-$digest"
fi
build_abi() (
    set -eu
    abi_name=$1
    mkdir -p "$work/$abi_name"
    cd "$work/$abi_name"
    case "$1" in
     armeabi-v7a) arch=arm; target=armv7a-linux-androideabi14; abi=arm-linux-androideabi; machine=arm; cpu=armv7-a; conf="--enable-neon"; extra="-mfloat-abi=softfp -march=armv7-a -mfpu=vfpv3-d16";;
     x86) arch=x86; target=i686-linux-android14; abi=i686-linux-android; machine=x86; cpu=i686; conf="--disable-asm --disable-x86asm"; extra="-mstackrealign -msse3";;
     arm64-v8a) arch=aarch64; target=aarch64-linux-android21; cpu=armv8-a; conf="";extra="";;
     x86_64) arch=x86_64;target=x86_64-linux-android21;cpu=x86-64;conf="--disable-x86asm";extra="";;
     *) echo "Unknown ABI $1" >&2; exit 1 ;;
    esac
    flags="--target=$target"
    if [[ "$target" == *14 ]]; then
      libs="$NDK_17/platforms/android-14/arch-$machine/usr/lib"
      flags="$flags --sysroot=$NDK_17/sysroot -B$libs -L$libs -isystem $NDK_17/sysroot/usr/include/$abi"
    fi
    export TMPDIR="$PWD/temp"
    mkdir -p temp
    echo "Building $1 with $(command -v clang) and $(command -v make) in $PWD"
    identity=$(printf '%s\n' "$flags $extra" "$NDK_28" "$version" "$conf" | sha256sum)
    if [[ ! -f config.h || ! -f .configuration || $(cat .configuration) != "$identity" ]]; then
      if [[ -f ffbuild/config.mak ]]; then make distclean; fi
      bash "../$src/configure" --prefix=./dist --enable-cross-compile --target-os=android \
        --arch="$arch" --cpu="$cpu" --cc="clang $flags" --cxx="clang++ $flags" \
        --ar=llvm-ar --ld="clang $flags" --nm=llvm-nm --strip=llvm-strip --ranlib=llvm-ranlib \
        --enable-pic --enable-static --disable-shared --disable-doc --disable-programs \
        --disable-debug --disable-symver --disable-autodetect --disable-network \
        --disable-avdevice --disable-avfilter --disable-everything \
        --enable-decoder=h264,aac --enable-demuxer=mov --enable-parser=h264,aac \
        --enable-swscale --enable-swresample --enable-pthreads --disable-encoders \
        --extra-cflags="-O2 -ffunction-sections -fdata-sections -Wno-unused-command-line-argument $extra" \
        --extra-ldflags="-Wl,--gc-sections" $conf
      echo "$identity" > .configuration
    fi
    shell=/bin/sh
    if [[ $msys == yes ]]; then
        # Native Windows make cannot resolve MSYS absolute paths in includes.
        sed -i "s|$work/$src|../$src|g" Makefile ffbuild/config.mak
        shell=$(cygpath -m /usr/bin/sh.exe)
    fi
    libs=(libavformat/libavformat.a libavcodec/libavcodec.a libswresample/libswresample.a
          libswscale/libswscale.a libavutil/libavutil.a)
    make -j"$jobs" SHELL="$shell" V=0 "${libs[@]}"
    dest="$root/build/decoder/$abi_name"
    mkdir -p "$dest"
    binary="$dest/libpili_compat.so"
    read -r -a options <<< "$flags $extra"
    clang "${options[@]}" -std=c11 -Os -fPIC -fvisibility=hidden -shared \
        -I. -I"../$src" "$root/native/decoder.c" -o "$binary" \
        -Wl,--gc-sections,--no-undefined,--exclude-libs,ALL,-Bsymbolic,-z,max-page-size=16384,-soname,libpili_compat.so \
        -Wl,--start-group "${libs[@]}" -Wl,--end-group -lm -landroid -ljnigraphics -llog -ldl
    llvm-strip --strip-unneeded "$binary"
    if llvm-readelf -d "$binary" | grep -q TEXTREL; then
        echo "Text relocations in $binary" >&2
        exit 1
    fi
    echo "Built $abi_name"
)
if (( $# == 0 )); then set -- armeabi-v7a x86 arm64-v8a x86_64; fi
for platform in "$@"; do
    case "$platform" in
        armeabi-v7a|x86|arm64-v8a|x86_64) build_abi "$platform" ;;
        *) echo "Unknown ABI $platform" >&2; exit 1 ;;
    esac
done

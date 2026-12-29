#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p bin
blood --frozen build -o bin/forge.new
mv bin/forge.new bin/forge
cp textureforge.sh bin/textureforge
chmod +x bin/textureforge
if [ "$(uname)" = Darwin ] && command -v swiftc >/dev/null; then
    sh gpu/build.sh
fi

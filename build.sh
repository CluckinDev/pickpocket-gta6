#!/bin/sh
# Compiles the native module and puts the release archives in dist/.
set -eu
cd "$(dirname "$0")"
${CC:-cc} -shared -fPIC -O2 -s -Wall -Wextra -fvisibility=hidden pickpocket/src/pickpocket.c -o pickpocket/libpickpocket.so -lpthread
rm -rf dist
mkdir -p dist/pengvin
cp -r pickpocket dist/pengvin/
cp README.md LICENSE dist/pengvin/pickpocket/
if [ -d licenses ]; then cp -r licenses dist/pengvin/pickpocket/; fi
(cd dist/pengvin && zip -qrX ../pickpocket-1.1.3-pengvin.zip pickpocket)
rm -rf dist/pengvin dist/vise

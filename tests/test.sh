#!/bin/sh
# SDK=/pfad/zu/pcgeos-1-sdk-v2 sh tests/test.sh   (gcc, python3 mit unicorn, pillow)
set -eu
: "${SDK:=$(cd "$(dirname "$0")/../.." && pwd)/pcgeos-1-sdk-v2}"
cd "$(dirname "$0")/.."
mkdir -p out/test
printf '[map symbols out/test/g.map]\n%%include "kugeldr.nasm"\n' > out/test/g.nasm
nasm -f bin -I "$SDK/tools/ensemble12/" -I app/ out/test/g.nasm -o out/test/g.bin
python3 tests/run_tests.py out/test/g.bin out/test/g.map out/test

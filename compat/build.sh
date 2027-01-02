#!/bin/sh
set -eu
cd "$(dirname "$0")"
: "${1:?pass an absolute output directory}"
case "$1" in /*) ;; *) echo "expected an absolute output directory" >&2; exit 2 ;; esac
mkdir -p "$1"
clang -O2 -Wall -Wextra -Werror -fobjc-arc -dynamiclib -framework AppKit -framework CoreText \
    -install_name @rpath/libvela_ui.dylib Engine.m Scene.m Text.m ../native/Line.m -o "$1/libvela_ui.dylib"
cp vela_ui.h "$1/"

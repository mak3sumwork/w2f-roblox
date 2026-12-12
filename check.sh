#!/bin/sh
# Everything that must be clean before a change counts as done. Usage: ./check.sh
set -e
export PATH="$HOME/.rokit/bin:$PATH"
echo "== tests";      lune run tests
echo "== selene";     selene src tests tools
echo "== stylua";     stylua --check src tests tools
echo "== types";      luau-lsp analyze --platform=standard src/Shared
echo "== rojo build"; mkdir -p build && rojo build -o build/W2F.rbxl
echo "ALL CLEAN"

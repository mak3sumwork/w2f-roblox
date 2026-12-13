#!/bin/sh
# Everything that must be clean before a change counts as done. Usage: ./check.sh
set -e
export PATH="$HOME/.rokit/bin:$PATH"
echo "== tests";      lune run tests
echo "== selene";     selene src tests tools
echo "== stylua";     stylua --check src tests tools
echo "== types";      luau-lsp analyze --platform=standard src/Shared
# The Roblox scripts need the engine's type definitions (build/globalTypes.d.luau, downloaded once from luau-lsp's repo).
if [ -f build/globalTypes.d.luau ]; then
  echo "== client types"
  rojo sourcemap -o build/sourcemap.json
  out=$(luau-lsp analyze --definitions=build/globalTypes.d.luau --sourcemap=build/sourcemap.json src/Client src/Server 2>&1 | grep -v '^\[' | sort -u)
  if [ -n "$out" ]; then echo "$out"; exit 1; fi
else
  echo "== client types SKIPPED (no build/globalTypes.d.luau)"
fi
echo "== rojo build"; mkdir -p build && rojo build -o build/W2F.rbxl
echo "ALL CLEAN"

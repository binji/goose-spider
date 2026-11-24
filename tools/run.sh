#!/bin/sh
# tools/run.sh FILE.goose [-- args]: runs a program headless (no window),
# leaving out the warnings the libraries print. GOOSE names the compiler.
GOOSE_GFX_HEADLESS=1 "${GOOSE:-goose}" "$@" 2>&1 |
    awk '/goose_(gfx2d|imgui|gfx)\/[a-z_\/]*\.goose:[0-9]+: warning/{skip=3} skip>0{skip--; next} {print}'

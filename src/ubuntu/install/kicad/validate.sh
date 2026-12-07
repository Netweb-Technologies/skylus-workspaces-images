#!/usr/bin/env bash

set -Eeuo pipefail

echo "================================================"
echo " Skylus Workspaces - KiCad Validation"
echo "================================================"

echo "========== APPLICATION COMMANDS =========="

for CMD in \
    kicad \
    kicad-cli \
    eeschema \
    pcbnew \
    gerbview \
    pcb_calculator \
    bitmap2component \
    kicad-launch \
    wmctrl
do

    printf '%-25s %s\n' \
        "$CMD" "$(command -v "$CMD")"

done

echo "========== KICAD VERSION =========="

kicad-cli version

echo "========== CLI FUNCTIONALITY =========="

kicad-cli pcb --help
kicad-cli sch --help

echo "========== LIBRARY VALIDATION =========="

for PACKAGE in \
    kicad-symbols \
    kicad-footprints \
    kicad-packages3d \
    kicad-templates
do

    dpkg-query -W \
        -f='${Package} ${Version} ${Status}\n' \
        "$PACKAGE"

    STATUS="$(dpkg-query -W -f='${Status}' "$PACKAGE")"

    [[ "$STATUS" == "install ok installed" ]]

done

SYMBOLS="$(
    find /usr/share/kicad \
        -type f -name '*.kicad_sym' |
    wc -l
)"

FOOTPRINTS="$(
    find /usr/share/kicad \
        -type f -name '*.kicad_mod' |
    wc -l
)"

MODELS="$(
    find /usr/share/kicad \
        -type f \
        \( -iname '*.step' -o -iname '*.wrl' \
           -o -iname '*.stp' \) |
    wc -l
)"

echo "Symbol library files: $SYMBOLS"
echo "PCB footprints:       $FOOTPRINTS"
echo "3D model files:       $MODELS"

[[ "$SYMBOLS" -gt 0 ]]
[[ "$FOOTPRINTS" -gt 0 ]]
[[ "$MODELS" -gt 0 ]]

echo "OFFLINE LIBRARIES: PASS"

echo "========== PCB EXPORT VALIDATION =========="

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/test.kicad_pcb" <<'BOARD'
(kicad_pcb
    (version 20240108)
    (generator pcbnew)
    (general
        (thickness 1.6)
    )
    (paper "A4")
    (layers
        (0 "F.Cu" signal)
        (31 "B.Cu" signal)
        (36 "B.SilkS" user "B.Silkscreen")
        (37 "F.SilkS" user "F.Silkscreen")
        (38 "B.Mask" user)
        (39 "F.Mask" user)
        (44 "Edge.Cuts" user)
    )
    (gr_rect
        (start 100 100)
        (end 130 120)
        (stroke
            (width 0.05)
            (type default)
        )
        (fill none)
        (layer "Edge.Cuts")
    )
)
BOARD

kicad-cli pcb export gerbers \
    --layers Edge.Cuts \
    --output "$TMP/gerbers/" \
    "$TMP/test.kicad_pcb"

test -d "$TMP/gerbers"

COUNT="$(find "$TMP/gerbers" -type f -size +0c | wc -l)"

[[ "$COUNT" -gt 0 ]]

echo "GERBER EXPORT: PASS"

echo "============================================"
echo " KICAD VALIDATION: PASS"
echo "============================================"


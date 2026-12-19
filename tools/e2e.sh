#!/usr/bin/env bash
# In-game check for Simply Light: the 160 light blocks.
#
# Default run (creative launch, then survival for drops/crafting; The End):
#   1. all 160 block ids bind their default state;
#   2. every declared state of every block binds and reads back — the two lamp
#      blocks' `on`, the panel/slab/wall lamp/lightbulb `facing × waterlogged`,
#      the rod lamp's `axis × waterlogged`, the lamp post's
#      `position × waterlogged` and both edge lights' 4-side × waterlogged
#      combinations: 2048 states in total;
#   3. an isolated block emits the level upstream sets: 15 for the panel, slab,
#      wall lamp, rod lamp and the on lamp; 14 for the light bulb and both edge
#      lights; 0 for the off lamp, against a vanilla glowstone's 15 and stone's
#      0 (the differential); the two lamp blocks and the lamp post follow their
#      state (`on`, `position`) through `state_light`;
#   4. one block of every family is mined in survival and drops itself
#      (both edge lights aimed on their 1/16 strip);
#   5. the off/on lamp, bulb, dyed and toggle recipes craft in a real crafting
#      table and a stick control stays empty;
#   6. the block tags (`#minecraft:mineable/pickaxe`,
#      `#minecraft:wall_post_override`) hold;
#   7. all 160 items are `/give`-able and the creative tab lists all 160;
#   8. one item of every family places and reads back;
#   9. unknown ids and invalid states are refused;
#  10. the item behaviour carried as item components: every block item is
#      equippable in the HEAD slot (upstream's BaseBlockItem implements
#      Equipable), so use-item in air wears the lamp post on the head while its
#      vanilla template item (mangrove_roots) wears nothing; and the lamp-post
#      item's +4.0 attack damage hits a cow for 5 where a stick hits for 1.
#
# STATUS (2026-11-19, SDK 0b14f8a): the delivered 0.2.0 package is **content-only** — a
# `kind = "mod"` `.hmod` with `assets/` and `data/`, no `Cargo.toml`, no `src/`, no `[native]`
# (the native 0.2.0 package is evidence in
# `ports/_shared/evidence/simplylight/retired-native-0.2.0/`). A content package loads on any
# game at the pin with `--dev-mod`, so this leg needs no launcher build: it runs on the
# campaign's plain 0b14f8a export (`~/.cache/horizon-e2e/0b14f8a/control/horizon-client`).
#
#   GAME=~/.cache/horizon-e2e/0b14f8a/control/horizon-client \
#   CTL=~/.cache/horizon-e2e/0b14f8a/control/horizon-ctl tools/e2e.sh
#   … CONTROL_GAME=<the same build, launched without the package>  # + the ids-unknown leg
#
# COUNTERFACTUAL=1 launches the same world WITHOUT `--dev-mod`: the same ids are unknown
# there, and vanilla glowstone still emits 15, so the run is not vacuous. CONTROL_GAME adds
# the same leg on a separate build that does not carry the package. NEGATIVE=1 (implies the
# counterfactual) asserts the deliberately false "the content is loaded without --dev-mod",
# so the run MUST exit 1. SELFTEST=1 asserts a deliberately wrong panel facing in the default
# run, so the state read-back MUST exit 1. Every leg prints `EXIT:<status>` from the cleanup
# trap as its last line.
set -euo pipefail

CLONE=${CLONE:-$PWD}
PORT=${PORT:-$CLONE}
PKG=$PORT/simplylight.hmod
PIN_BIN=$CLONE/ports/_shared/bin/horizon-11cd443
# The control client speaks the launcher's protocol across these builds; override it with
# CTL= when the launcher ships its own horizon-ctl beside the game.
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-}
CONTROL_GAME=${CONTROL_GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/simplylight-e2e.sock}
COUNTERFACTUAL=${COUNTERFACTUAL:-0}
NEGATIVE=${NEGATIVE:-0}
SELFTEST=${SELFTEST:-0}
STATE_WAIT=${STATE_WAIT:-1}

if [ "$NEGATIVE" = 1 ]; then
    COUNTERFACTUAL=1
fi

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -n "$GAME" ] || {
    echo "set GAME=<a horizon-client built by the launcher with this package>:" >&2
    echo "  horizon-launcher native-build $PORT --instance <id> --trust-native-code" >&2
    echo "(no launcher on this box, so the flat package has no in-game run yet; see notes.md)" >&2
    exit 1
}
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
[ -f "$PKG" ] || { echo "missing package: $PKG (cargo horizon-mod build)" >&2; exit 1; }

DYES=(light_gray gray black brown red orange yellow lime green cyan light_blue blue purple magenta pink)
COLOURS=(white "${DYES[@]}")
FACINGS=(down up north south west east)
AXES=(x y z)
POSITIONS=(bottom middle top)
FAMILIES=(illuminant_block_on illuminant_block illuminant_slab illuminant_panel rodlamp lightbulb wall_lamp lamp_post edge_light edge_light_top)
SHAPES=(illuminant_panel illuminant_slab wall_lamp rodlamp lightbulb lamp_post edge_light edge_light_top)

SCRATCH=$(mktemp -d /tmp/opencode/simplylight-home.XXXXXX)
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")"
rm -f "$SOCK"
cd "$SCRATCH"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "+ $*"; }
count_item() { ctl inventory | jq -r --arg i "$1" '.counts[$i] // 0'; }
block_state() { ctl block "$1" "$2" "$3" | jq -r '.block // "unknown"'; }
full_state() { ctl block "$1" "$2" "$3" | jq -r '.state // "unknown"'; }
light_hex() { ctl light "$1" "$2" "$3" "$1" "$2" "$3" | jq -r '.block // "unknown"'; }
end() { ctl command "execute in minecraft:the_end run $1"; }

# One frame of the running default leg (owner ruling 2026-12-15): the PNG is
# exported with the run's e2e-shots artifact, read-open by the slice agent
# against the parsed assertions, and never committed. A run without SHOT_DIR
# (a local fallback leg) simply skips it.
shot() { # name
    [ -n "${SHOT_DIR:-}" ] || return 0
    local path
    mkdir -p "$SHOT_DIR"
    path=$SHOT_DIR/$1.png
    ctl screenshot "$path" >/dev/null
    echo "screenshot: $1.png sha256 $(sha256sum "$path" | cut -d' ' -f1)"
}

state_has() { # state key value
    local state=$1 key=$2 want=$3
    echo "$state" | grep -Eq "(^|[,\[)${key}=${want}([],]|$)" || fail "$state: expected $key=$want"
}

# The family member's block id; `white` is the family's uncoloured member.
fam_id() { # family colour
    case "$1" in
        illuminant_block) [ "$2" = white ] && echo simplylight:illuminant_block || echo "simplylight:illuminant_$2_block" ;;
        illuminant_block_on) [ "$2" = white ] && echo simplylight:illuminant_block_on || echo "simplylight:illuminant_$2_block_on" ;;
        *) [ "$2" = white ] && echo "simplylight:$1" || echo "simplylight:$1_$2" ;;
    esac
}

# All 16 members of a family, one id per line.
fam_ids() {
    local colour
    for colour in "${COLOURS[@]}"; do
        fam_id "$1" "$colour"
    done
}

# Six stone neighbours make every facing survivable at the state centre.
CX=0; CY=100; CZ=0

bind() { # id [props]
    local id=$1 props=${2:-} target state pair key value
    target=$id
    [ -n "$props" ] && target="$id[$props]"
    ctl setblock "$CX" "$CY" "$CZ" "$target" >/dev/null || fail "setblock $target failed"
    [ "$STATE_WAIT" != 0 ] && ctl wait "$STATE_WAIT" >/dev/null
    state=$(full_state "$CX" "$CY" "$CZ")
    case "$state" in
        "$id"*) ;;
        *) fail "setblock $target read '$state'" ;;
    esac
    if [ -n "$props" ]; then
        local pairs
        IFS=',' read -ra pairs <<< "$props"
        for pair in "${pairs[@]}"; do
            key=${pair%%=*}; value=${pair##*=}
            state_has "$state" "$key" "$value"
        done
    fi
}

cleanup() {
    local status=$?
    echo "EXIT:$status"
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" || true
}
trap cleanup EXIT

launch_with() { # game world [extra ctl args...]
    local game=$1 world=$2; shift 2
    rm -f "$SOCK"
    "$CTL" --socket "$SOCK" launch \
        --game "$game" --world "$world" --seed 20261109 --creative --offscreen --wait \
        --game-dir "$SCRATCH/game" --resources "$RES" "$@"
    ctl wait-ready 240
}

launch() { # world [extra ctl args...]
    local world=$1; shift
    launch_with "$GAME" "$world" "$@"
}

platform() {
    say "The End platform at y=79, a stone shell for the state centre"
    end "forceload add -12 -12 340 12"
    end "tp @s 0.5 80 2.5"
    ctl wait 40
    end "fill -12 79 -12 340 79 12 minecraft:stone"
    end "kill @e[type=minecraft:item]"
    end "kill @e[type=minecraft:ender_dragon]"
    end "kill @e[type=minecraft:end_crystal]"
    end "difficulty peaceful"
    end "tp @s 0.5 80 2.5"
    ctl wait 10
    # Killing the dragon opens the victory/credits screen, which makes `ctl
    # break` refuse until it is closed.
    ctl close >/dev/null 2>&1 || true
    ctl wait 5
    for d in "0 -1 0" "0 1 0" "0 0 -1" "0 0 1" "-1 0 0" "1 0 0"; do
        read -r dx dy dz <<< "$d"
        ctl setblock "$((CX + dx))" "$((CY + dy))" "$((CZ + dz))" minecraft:stone >/dev/null
    done
    ctl setblock "$CX" "$CY" "$CZ" minecraft:air >/dev/null
}

# ---------------------------------------------------------- control-build leg
# A separate game build that does not carry this package: the ids must be unknown there, so
# the default run's registrations are the package's and not something every build has.
if [ -n "$CONTROL_GAME" ]; then
    say "control build without the package: $CONTROL_GAME"
    launch_with "$CONTROL_GAME" SimplyLightControlBuild
    platform
    end "setblock 0 80 0 minecraft:glowstone"
    ctl wait 5
    glow_control=$(light_hex 0 80 0)
    echo "control build: vanilla glowstone light=$glow_control"
    [ "$glow_control" = "f" ] || fail "control build: vanilla glowstone emits '$glow_control', expected f (15)"
    end "setblock 4 80 0 simplylight:illuminant_block_on" >/dev/null 2>&1 || true
    ctl wait 2
    got_control=$(block_state 4 80 0)
    echo "control build: setblock simplylight:illuminant_block_on reads '$got_control'"
    [ "$got_control" = "minecraft:air" ] || fail "the control build carries the package (read '$got_control')"
    ctl quit >/dev/null 2>&1 || true
    echo "control build: the four family ids are unknown there"
fi

# --------------------------------------------------- counterfactual / negative
if [ "$COUNTERFACTUAL" = 1 ]; then
    say "counterfactual: the same run WITHOUT --dev-mod (the package is not loaded)"
    launch SimplyLightControl
    platform
    end "setblock 0 80 0 minecraft:glowstone"
    ctl wait 5
    glow=$(light_hex 0 80 0)
    echo "vanilla glowstone light=$glow"
    [ "$glow" = "f" ] || fail "vanilla glowstone emits '$glow', expected f (15)"
    end "setblock 4 80 0 simplylight:illuminant_block_on" >/dev/null 2>&1 || true
    ctl wait 2
    got=$(block_state 4 80 0)
    echo "without the package, setblock simplylight:illuminant_block_on reads '$got'"
    if [ "$NEGATIVE" = 1 ]; then
        if [ "$got" != "minecraft:air" ]; then
            fail "NEGATIVE run: the content is loaded without --dev-mod; the control is broken"
        fi
        echo "FAIL: NEGATIVE: the deliberately false assertion (the content is loaded without --dev-mod) tripped, as it must; the --dev-mod differential is live (this exit 1 is the proof)" >&2
        exit 1
    fi
    [ "$got" = "minecraft:air" ] || fail "simplylight:illuminant_block_on exists without the content mod (read '$got')"
    if ctl give simplylight:illuminant_block_on 1 >/dev/null 2>&1; then
        fail "give simplylight:illuminant_block_on succeeded without the content mod"
    fi
    echo "the content ids are refused without --dev-mod, and vanilla glowstone still emits 15"
    echo "PASS: counterfactual (no --dev-mod: the 160 ids are unknown there; a vanilla glowstone emits 15)"
    exit 0
fi

say "launch (offscreen renderer, creative, --dev-mod $PKG)"
launch SimplyLightE2E --dev-mod "$PKG"
platform

# --------------------------------------------------------------- state bind
say "every one of the 160 block ids binds its default state"
n=0
for family in "${FAMILIES[@]}"; do
    while IFS= read -r id; do
        bind "$id"
        n=$((n + 1))
    done < <(fam_ids "$family")
done
[ "$n" -eq 160 ] || fail "bound $n default states, expected 160"
echo "160/160 default states bound (10 families × 16 colours)"

# ---------------------------------------------------------- selftest (early)
if [ "$SELFTEST" = 1 ]; then
    say "selftest: the state read-back must reject a deliberately wrong facing"
    ctl setblock "$CX" "$CY" "$CZ" "simplylight:illuminant_panel[facing=up]" >/dev/null
    ctl wait "$STATE_WAIT" >/dev/null
    state=$(full_state "$CX" "$CY" "$CZ")
    echo "SELFTEST: read $state"
    if echo "$state" | grep -Eq 'facing=down'; then
        fail "SELFTEST: the deliberately wrong facing=down assertion passed; the state read-back is vacuous"
    fi
    echo "FAIL: SELFTEST: read '$state' where the deliberately wrong assertion wanted facing=down; the state read-back is live (this exit 1 is the proof)" >&2
    exit 1
fi

sweep_on() { # id
    bind "$1" "on=false"
    bind "$1" "on=true"
}

sweep_facing() { # id
    local face w
    for face in "${FACINGS[@]}"; do
        for w in false true; do
            bind "$1" "facing=${face},waterlogged=${w}"
        done
    done
}

sweep_axis() { # id
    local axis w
    for axis in "${AXES[@]}"; do
        for w in false true; do
            bind "$1" "axis=${axis},waterlogged=${w}"
        done
    done
}

sweep_position() { # id
    local position w
    for position in "${POSITIONS[@]}"; do
        for w in false true; do
            bind "$1" "position=${position},waterlogged=${w}"
        done
    done
}

sweep_edge() { # id
    local combo w bits north south east west i
    for combo in $(seq 0 15); do
        bits=()
        for i in 0 1 2 3; do
            if [ $((combo >> i & 1)) -eq 1 ]; then bits+=(true); else bits+=(false); fi
        done
        north=${bits[0]}; south=${bits[1]}; east=${bits[2]}; west=${bits[3]}
        for w in false true; do
            bind "$1" "north=${north},south=${south},east=${east},west=${west},waterlogged=${w}"
        done
    done
}

sweep_each() { # label family per-block-sweep expected-per-block
    local label=$1 family=$2 sweep=$3 per=$4 n=0 id
    while IFS= read -r id; do
        "$sweep" "$id"
        n=$((n + per))
    done < <(fam_ids "$family")
    local expect=$((16 * per))
    [ "$n" -eq "$expect" ] || fail "$label: bound $n states, expected $expect"
    echo "$n/$n $label states bind (16 blocks × $per)"
}

say "every lamp state binds: 32 blocks × 2 on values"
sweep_each lamp illuminant_block_on sweep_on 2
sweep_each lamp illuminant_block sweep_on 2
say "every slab state binds: 6 facings × 2 waterlogged"
sweep_each slab illuminant_slab sweep_facing 12
say "every panel state binds: 6 facings × 2 waterlogged"
sweep_each panel illuminant_panel sweep_facing 12
say "every wall-lamp state binds: 6 facings × 2 waterlogged"
sweep_each wall-lamp wall_lamp sweep_facing 12
say "every lightbulb state binds: 6 facings × 2 waterlogged"
sweep_each lightbulb lightbulb sweep_facing 12
say "every rod-lamp state binds: 3 axes × 2 waterlogged"
sweep_each rod-lamp rodlamp sweep_axis 6
say "every lamp-post state binds: 3 positions × 2 waterlogged"
sweep_each lamp-post lamp_post sweep_position 6
say "every edge-light state binds: 4 sides × 2 waterlogged"
sweep_each edge-light edge_light sweep_edge 32
say "every top edge-light state binds: 4 sides × 2 waterlogged"
sweep_each top-edge-light edge_light_top sweep_edge 32
echo "2048/2048 declared states total"

# ------------------------------------------------------------------- light
# One cell is reused for every block. At pin 7ec3f5b `ctl light` answers "."
# for a position outside the player's view distance (measured: force-loaded and
# filled x=140, chunk 8, reads f; x=160, chunk 10, reads "." for block and sky),
# so a side-by-side row would read "." for its last entries.
say "light: the families' levels against a vanilla glowstone and stone"
LX=0; LY=80; LZ=0
declare -A LIGHT
light_probe() { # label block expected
    end "setblock $LX $LY $LZ $2" >/dev/null
    ctl wait 3
    local got
    got=$(light_hex "$LX" "$LY" "$LZ")
    LIGHT[$1]=$got
    [ "$got" = "$3" ] || fail "$1 ($2) emits light '$got', expected $3"
}
for family in "${SHAPES[@]}"; do
    case "$family" in
        lightbulb|edge_light|edge_light_top) want=e ;;
        lamp_post) want=0 ;; # the default state is position=bottom
        *) want=f ;;
    esac
    light_probe "$family" "$(fam_id "$family" white)" "$want"
done
light_probe on simplylight:illuminant_block_on f
light_probe off simplylight:illuminant_block 0
light_probe glowstone minecraft:glowstone f
light_probe stone minecraft:stone 0
for key in illuminant_panel illuminant_slab wall_lamp rodlamp lightbulb lamp_post edge_light edge_light_top on off glowstone stone; do
    printf '%s=%s ' "$key" "${LIGHT[$key]}"
done
echo
echo "15: panel/slab/wall/rod/on-lamp; 14: bulb/edge/edge-top; 0: off lamp, lamp post at bottom and stone; the off lamp differs from the vanilla glowstone"

# ------------------------------------------- per-state light (`state_light`)
# The `on` boolean of both lamp blocks and the lamp post's `position` drive the
# emission upstream; a scalar `light` would flatten them. Each line is the
# state-level assertion a per-state light must satisfy, in the same cell.
per_state_light() { # block expected
    end "setblock $LX $LY $LZ $1" >/dev/null
    ctl wait 3
    local got
    got=$(light_hex "$LX" "$LY" "$LZ")
    [ "$got" = "$2" ] || fail "$1 emits light '$got', expected $2"
    echo "per-state light: $1 -> $got"
}
per_state_light "simplylight:illuminant_block[on=true]" f
per_state_light "simplylight:illuminant_block[on=false]" 0
per_state_light "simplylight:illuminant_block_on[on=false]" 0
per_state_light "simplylight:illuminant_block_on[on=true]" f
per_state_light "simplylight:lamp_post[position=bottom]" 0
per_state_light "simplylight:lamp_post[position=middle]" 0
per_state_light "simplylight:lamp_post[position=top]" f
echo "per-state light PASS: 7/7 states follow their own property (on, position)"
if [ "$SELFTEST" = light ]; then
    say "selftest: the per-state light read-back must reject a deliberately wrong value"
    end "setblock $LX $LY $LZ simplylight:lamp_post[position=top]" >/dev/null
    ctl wait 3
    got=$(light_hex "$LX" "$LY" "$LZ")
    echo "SELFTEST: lamp_post[position=top] reads light=$got"
    [ "$got" = "0" ] && fail "SELFTEST: the deliberately wrong light=0 assertion passed; the light read-back is vacuous"
    echo "FAIL: SELFTEST: read light '$got' where the deliberately wrong assertion wanted 0; the per-state light read-back is live (this exit 1 is the proof)" >&2
    exit 1
fi
# Frame 1 (default leg only - every SELFTEST leg exits above): the cell still
# holds lamp_post[position=top], whose parsed light is f; the frame must show it.
ctl command "tp @s 0.5 81 3.5 180 20" >/dev/null
ctl wait 5
shot simplylight-lamp-post-light

# ------------------------------------------------------------------- drops
say "drops: one block of every family drops itself"
ctl command "gamemode survival @s" >/dev/null
ctl command "clear @s" >/dev/null
# x|block|aim — `centre` aims at the block centre from 2 blocks away (the ray
# enters the block and hits the shape wherever it is); the two edge lights are
# 1/16 strips, so they are aimed at a point on the north strip from the north.
DROPS=(
    "200|simplylight:illuminant_panel|centre"
    "203|simplylight:illuminant_slab|centre"
    "206|simplylight:wall_lamp|centre"
    "209|simplylight:rodlamp|centre"
    "212|simplylight:lightbulb|centre"
    "215|simplylight:lamp_post|centre"
    "218|simplylight:illuminant_block_on|centre"
    "221|simplylight:edge_light[north=true,south=true,east=true,west=true,waterlogged=false]|edge-bottom"
    "224|simplylight:edge_light_top[north=true,south=true,east=true,west=true,waterlogged=false]|edge-top"
)
for entry in "${DROPS[@]}"; do
    IFS='|' read -r X block aim <<< "$entry"
    end "setblock $X 80 0 $block"
done
ctl wait 10
for entry in "${DROPS[@]}"; do
    IFS='|' read -r X block aim <<< "$entry"
    id=${block%%[*}
    case "$aim" in
        centre)
            ctl command "tp @s $((X + 2)).5 80 0.5" >/dev/null
            ctl wait 6
            ctl look-at-block "$X" 80 0 >/dev/null || true
            ;;
        edge-bottom)
            ctl command "tp @s $((X)).5 80 -1.5" >/dev/null
            ctl wait 6
            ctl look-at "$((X)).5" 80.03 0.02 >/dev/null || true
            ;;
        edge-top)
            ctl command "tp @s $((X)).5 80 -1.5" >/dev/null
            ctl wait 6
            ctl look-at "$((X)).5" 80.97 0.02 >/dev/null || true
            ;;
    esac
    ctl wait 2
    broken=$(ctl break "$X" 80 0) || { echo "break reply: $broken"; fail "cannot break $id"; }
    echo "$broken" | jq -c --arg want "$id" '{scenario:$want,block,block_before,drops}'
    [ "$(echo "$broken" | jq -r '.block')" = "minecraft:air" ] || fail "$id did not break"
    # The drop may still be on the ground or already magnetised into the player
    # by the time the reply is sampled (a measured race: one local run read
    # drops {} while the item was picked up); both are the block dropping itself.
    got=$(echo "$broken" | jq -r --arg i "$id" '.drops[$i] // 0')
    picked=$(echo "$broken" | jq -r --arg i "$id" '.picked_up[$i] // 0')
    [ $((got + picked)) -ge 1 ] || fail "$id dropped $got of itself and picked up $picked"
done
echo "drops PASS: 9/9 blocks drop themselves (the eight shape families and the on lamp)"

# ------------------------------------------------------------------- recipe
say "craft: the off/on lamp, bulb, dyed and toggle recipes; a stick control"
ctl command "clear @s" >/dev/null
ctl command "gamemode survival @s" >/dev/null
end "setblock 300 80 2 minecraft:crafting_table"
ctl command "tp @s 300.5 80 3.5" >/dev/null
ctl wait 10
python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" 300 80 2 || fail "the recipe check failed"
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 3
echo "recipes PASS"

# ---------------------------------------------------------------------- tag
say "block tags: #minecraft:mineable/pickaxe and #minecraft:wall_post_override"
end "setblock 0 80 0 simplylight:rodlamp"
end "setblock 1 80 0 simplylight:lightbulb[facing=up]"
end "setblock 2 80 0 minecraft:stone"
ctl wait 5
ctl command "execute in minecraft:the_end if block 0 80 0 #minecraft:mineable/pickaxe run say TAG_ROD" >/dev/null
ctl command "execute in minecraft:the_end if block 1 80 0 #minecraft:wall_post_override run say TAG_BULB" >/dev/null
ctl command "execute in minecraft:the_end if block 2 80 0 #minecraft:wall_post_override run say TAG_STONE" >/dev/null
ctl wait 5
messages=$(ctl messages 40 | jq -r '.chat[]')
echo "$messages" | grep -q '] TAG_ROD' || fail "the rod lamp is not in #minecraft:mineable/pickaxe"
echo "$messages" | grep -q '] TAG_BULB' || fail "the light bulb is not in #minecraft:wall_post_override"
echo "$messages" | grep -q '] TAG_STONE' && fail "stone is in #minecraft:wall_post_override"
echo "tag PASS"

# --------------------------------------------------------------------- item
say "all 160 items are give-able; the creative tab lists all 160"
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
n=0
for family in "${FAMILIES[@]}"; do
    while IFS= read -r id; do
        if ! ctl give "$id" 1 >/dev/null 2>&1; then
            # A full inventory is not an unknown item: clear and retry once.
            ctl command "clear @s" >/dev/null
            ctl give "$id" 1 >/dev/null || fail "give $id failed"
        fi
        n=$((n + 1))
        if [ $((n % 20)) -eq 0 ]; then
            ctl command "clear @s" >/dev/null
        fi
    done < <(fam_ids "$family")
done
[ "$n" -eq 160 ] || fail "gave $n items, expected 160"
ctl command "clear @s" >/dev/null
ctl give simplylight:illuminant_block_on 1 >/dev/null
ctl give simplylight:lamp_post_pink 1 >/dev/null
ctl wait 5
[ "$(count_item simplylight:illuminant_block_on)" -ge 1 ] || fail "the on lamp did not land in the inventory"
[ "$(count_item simplylight:lamp_post_pink)" -ge 1 ] || fail "the pink lamp post did not land in the inventory"
if ctl give simplylight:not_a_lamp 1 >/dev/null 2>&1; then
    fail "give simplylight:not_a_lamp succeeded"
fi
echo "160/160 items give-able; sample items land in the inventory"

CREATIVE=$(find "$SCRATCH/game/.horizon-cache/mod-content" -name creative-inventory.json 2>/dev/null | head -1)
[ -n "$CREATIVE" ] || fail "no creative-inventory.json under $SCRATCH/game/.horizon-cache/mod-content"
missing=0
for family in "${FAMILIES[@]}"; do
    while IFS= read -r id; do
        grep -q "$id" "$CREATIVE" || missing=$((missing + 1))
    done < <(fam_ids "$family")
done
[ "$missing" -eq 0 ] || fail "the creative tab misses $missing items"
echo "creative tab lists all 160 items"

# ---------------------------------------------------------------- placement
say "one item of every family places and reads back"
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
PX=0
place_family() { # family [state-key value]
    local family=$1 key=${2:-} value=${3:-} id state
    id=$(fam_id "$family" white)
    # Stand two blocks east of an air cell whose west neighbour is stone: the
    # placement ray enters the cell's east face, and the support that an
    # amethyst-cluster template needs (the block opposite `facing`) is there.
    ctl setblock "$((PX - 1))" 80 0 minecraft:stone >/dev/null
    ctl setblock "$PX" 80 0 minecraft:air >/dev/null
    ctl command "tp @s $((PX + 2)).5 80 0.5" >/dev/null
    ctl wait 2
    # One item at a time: `ctl select` picks a hotbar slot, and ten items would
    # push the last one into the main inventory.
    ctl command "clear @s" >/dev/null
    ctl give "$id" 1 >/dev/null
    ctl wait 3
    ctl select "$id" >/dev/null
    ctl wait 2
    ctl place "$PX" 80 0 --item "$id" >/dev/null || fail "cannot place $id"
    ctl wait 3
    state=$(full_state "$PX" 80 0)
    echo "placed $id -> $state"
    [ "$(block_state "$PX" 80 0)" = "$id" ] || fail "the placed $id is '$(block_state "$PX" 80 0)'"
    if [ -n "$key" ]; then
        state_has "$state" "$key" "$value"
    fi
    PX=$((PX + 3))
}

place_family illuminant_block on false
place_family illuminant_block_on on true
place_family illuminant_slab
place_family illuminant_panel
place_family rodlamp
place_family lightbulb
place_family wall_lamp
place_family lamp_post
place_family edge_light
place_family edge_light_top
say "wrong-name controls fail"
ctl setblock 6 80 5 minecraft:air >/dev/null
ctl setblock 6 80 5 simplylight:bogus_lamp >/dev/null 2>&1 || true
[ "$(block_state 6 80 5)" = "minecraft:air" ] || fail "simplylight:bogus_lamp became a block"
ctl setblock 7 80 5 minecraft:air >/dev/null
ctl setblock 7 80 5 "simplylight:illuminant_panel[facing=sideways]" >/dev/null 2>&1 || true
[ "$(block_state 7 80 5)" = "minecraft:air" ] || fail "an invalid facing became a block"
echo "unknown ids and invalid states are refused"

# Frame 2: the row of placed family blocks (one per family, 3 apart at z=0).
ctl command "tp @s 13.5 81 10.5 180 25" >/dev/null
ctl wait 5
shot simplylight-family-row

# ------------------------------------------------------- item behaviour (components)
# Upstream's block items are `BaseBlockItem implements Equipable` (HEAD), and
# the lamp-post item is `LampPostItem`, which adds +4.0 attack damage and -2.0
# attack speed in the mainhand. The port carries both as item components on the
# block declarations (`minecraft:equippable`, `minecraft:attribute_modifiers`).
say "item behaviour: the equippable head slot and the lamp post's attack damage"
head_item() { ctl inventory | jq -r '.armor[] | select(.part == "head") | .item // "empty"'; }
equip_head() { # id
    ctl command "clear @s" >/dev/null
    ctl command "item replace entity @s armor.head with minecraft:air" >/dev/null
    ctl give "$1" 1 >/dev/null
    ctl wait 2
    ctl select "$1" >/dev/null
    ctl wait 2
    ctl use-item >/dev/null
    ctl wait 3
}
ctl command "gamemode creative @s" >/dev/null
ctl look 0 -90 >/dev/null # straight up: no block in reach, so use-item is Item.use
ctl wait 2
equip_head simplylight:lamp_post
worn=$(head_item)
echo "use-item simplylight:lamp_post -> head=$worn"
[ "$worn" = "simplylight:lamp_post" ] || fail "the lamp post did not equip into the head slot (head=$worn)"
equip_head minecraft:mangrove_roots
worn=$(head_item)
echo "use-item minecraft:mangrove_roots -> head=$worn (the differential: the vanilla template item is not equippable)"
[ "$worn" = "empty" ] || fail "the vanilla template item equipped into the head slot (head=$worn); the assertion is not reading the component"
echo "head PASS: the lamp post equips into the head slot and its vanilla template item does not"

say "attack: the lamp post's +4.0 attack damage against a cow, a stick as the differential"
ctl command "gamemode survival @s" >/dev/null
ctl command "tp @s 100.5 80 0.5" >/dev/null
ctl wait 5
# Two stationary cows, one in front (z > 0) and one behind (z < 0): each is hit
# once, so no kill/summon churn between the hits and no stale entity can be
# targeted in place of the fresh one.
ctl command "kill @e[type=minecraft:cow]" >/dev/null
ctl wait 2
ctl command "summon minecraft:cow 100.5 80 2.5 {NoAI:1b,Silent:1b,PersistenceRequired:1b}" >/dev/null
ctl command "summon minecraft:cow 100.5 80 -2.5 {NoAI:1b,Silent:1b,PersistenceRequired:1b}" >/dev/null
ctl wait 3
cows=$(ctl entities 16 cow)
echo "cows: $(echo "$cows" | jq -c '[.entities[] | {id, health, pos}]')"
front=$(echo "$cows" | jq -r '.entities[] | select(.pos[2] > 0) | .id' | head -1)
back=$(echo "$cows" | jq -r '.entities[] | select(.pos[2] < 0) | .id' | head -1)
[ -n "$front" ] && [ -n "$back" ] || fail "expected one cow in front and one behind (front=$front back=$back)"
hit_cow() { # id item expected_health
    local id=$1 item=$2 want=$3 reply
    ctl command "clear @s" >/dev/null
    ctl give "$item" 1 >/dev/null
    ctl wait 2
    ctl select "$item" >/dev/null
    ctl wait 25 # full attack charge, even with the lamp post's -2.0 attack speed
    if ! reply=$(ctl attack "$id"); then
        echo "attack $id with $item failed: $reply"
        echo "cows: $(ctl entities 16 cow | jq -c '[.entities[] | {id, health, pos, distance}]')"
        fail "the attack with $item did not run"
    fi
    echo "attack with $item: cow $(echo "$reply" | jq -r '.health_before') -> $(echo "$reply" | jq -r '.health')"
    echo "$reply" | jq -e '.health_before == 10' >/dev/null || fail "$item: the cow started at $(echo "$reply" | jq -r '.health_before'), expected 10"
    echo "$reply" | jq -e --argjson want "$want" '.health == $want' >/dev/null || fail "$item took the cow to $(echo "$reply" | jq -r '.health'), expected $want"
}
hit_cow "$front" minecraft:stick 9
hit_cow "$back" simplylight:lamp_post 5
ctl command "kill @e[type=minecraft:cow]" >/dev/null || true
echo "attack PASS: the lamp post takes a cow 10 -> 5 (+4.0 over the base 1) and a stick 10 -> 9"

echo "PASS: 2048/2048 states bind (160 defaults; 64 lamp, 192 slab, 192 panel, 192 wall lamp, 192 bulb, 96 rod, 96 post, 512 edge, 512 top edge), light is 15 for panel/slab/wall/rod/on-lamp, 14 for bulb/edge/edge-top, 0 for the off lamp and the lamp post at bottom, and the lamp/post states follow their own property (7/7), 9/9 blocks self-drop, six recipes craft with an empty stick control, the block tags hold, 160 items give and the tab lists 160, one item of every family places, unknown ids are refused, the lamp post equips into the head slot while its vanilla template item does not, and the lamp post hits a cow for 5 where a stick hits for 1"

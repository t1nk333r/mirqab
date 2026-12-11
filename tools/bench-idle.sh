#!/usr/bin/env bash
# tools/bench-idle.sh — what the daemon costs (architecture §9.1).
#
#   tools/bench-idle.sh [--subscribe STREAM [--live]] [--tray] [--seconds N]
#                       [--runs N] [--max-cpu PCT] [--max-rss MIB] [--bin DIR]
#                       [--procs N]
#
# Starts `mirqab daemon --root tests/fixtures/root-desktop` on a private
# socket with a temporary HOME, waits 5 s, reads utime and stime (fields 14
# and 15 of /proc/<pid>/stat), sleeps N seconds (60), reads them again and
# divides the difference by N × CLK_TCK. Prints the percentage of one core,
# VmRSS, and the context switches of all its threads over the same time.
# With --subscribe it holds one subscription to STREAM for the measurement
# (with --live, a live one at 1000 ms) and applies that row's budget.
# With --tray the daemon gets a private session bus with a stand-in tray
# host (crates/mirqab/examples/sni_watcher.rs) and is measured once its
# tray item has registered: the window closed, the tray on (plan 004).
# Without it the daemon has no session bus, so no tray.
#
# Budgets: under 0.3 % and 15 MiB with no subscriber; under 1 % with a live
# subscription. --max-cpu and --max-rss override them. With --runs N it
# measures N times and judges the best run (CI is a shared, noisy machine).
# Exits 1 over budget, 2 when it cannot measure (no socat for --subscribe,
# an interface attached to the socket, a daemon that does not start).
#
# --procs N measures against a scratch copy of root-desktop whose user
# processes are cloned (tools/mkfixture.sh procs --clones K) until it
# holds at least N processes, and prints how many (plan 006, part 4:
# `--subscribe apps --max-cpu 1.5 --procs 400`). Nothing is committed.
#
# --bin DIR uses DIR/mirqab; otherwise it builds the release binary.
set -Eeuo pipefail
shopt -s inherit_errexit
cd "$(dirname "$0")/.."

stream="" live=0 tray=0 seconds=60 runs=1 max_cpu="" max_rss="" bin="" procs=""
while (($#)); do
    case $1 in
    --subscribe) stream=${2:?--subscribe needs a stream}; shift 2 ;;
    --live) live=1; shift ;;
    --tray) tray=1; shift ;;
    --seconds) seconds=${2:?}; shift 2 ;;
    --runs) runs=${2:?}; shift 2 ;;
    --max-cpu) max_cpu=${2:?}; shift 2 ;;
    --max-rss) max_rss=${2:?}; shift 2 ;;
    --bin) bin=${2:?}; shift 2 ;;
    --procs) procs=${2:?--procs needs a number}; shift 2 ;;
    -h | --help) sed -n '2,/^set -E/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) echo "bench-idle: unknown option $1" >&2; exit 64 ;;
    esac
done
((live == 0)) || [[ -n $stream ]] || { echo "bench-idle: --live needs --subscribe" >&2; exit 64; }
for v in "$seconds" "$runs" ${procs:+"$procs"}; do
    [[ $v =~ ^[1-9][0-9]*$ ]] || { echo "bench-idle: --seconds, --runs and --procs take a whole number from 1" >&2; exit 64; }
done
if [[ -z $max_cpu ]]; then
    if ((live)); then max_cpu=1; else max_cpu=0.3; fi
fi
[[ -n $max_rss ]] || max_rss=15
if [[ -n $stream ]] && ! command -v socat >/dev/null 2>&1; then
    echo "bench-idle: --subscribe needs socat" >&2
    exit 2
fi

if [[ -z $bin ]]; then
    cargo build --release --locked --quiet -p mirqab --bin mirqab
    # Where cargo just built it: with CARGO_TARGET_DIR set, ./target holds
    # at best a stale binary, and measuring that would quote old code.
    bin="${CARGO_TARGET_DIR:-$PWD/target}/release"
fi
watcher_bin=""
if ((tray)); then
    command -v dbus-daemon >/dev/null 2>&1 || { echo "bench-idle: --tray needs dbus-daemon" >&2; exit 2; }
    # The stand-in host is a test helper: a debug build is enough.
    cargo build --locked --quiet -p mirqab --example sni_watcher
    watcher_bin="${CARGO_TARGET_DIR:-$PWD/target}/debug/examples/sni_watcher"
fi
tck=$(getconf CLK_TCK)

# The socket path must stay under 108 bytes, so the scratch dir is in /tmp.
scratch="$(mktemp -d /tmp/mqbench.XXXXXX)"
# The daemon and the socat holding the subscription are children of this
# shell, never of a command substitution, so the trap below always knows
# them (review of PR #6: both leaked on every early exit).
daemon="" holder="" bus="" watcher="" napper="" fd_open=0
stop_children() {
    if ((fd_open)); then exec 3>&-; fd_open=0; fi
    [[ -z $napper ]] || { kill "$napper" 2>/dev/null || true; wait "$napper" 2>/dev/null || true; napper=""; }
    [[ -z $watcher ]] || { kill "$watcher" 2>/dev/null || true; wait "$watcher" 2>/dev/null || true; watcher=""; }
    [[ -z $bus ]] || { kill "$bus" 2>/dev/null || true; wait "$bus" 2>/dev/null || true; bus=""; }
    [[ -z $holder ]] || { kill "$holder" 2>/dev/null || true; wait "$holder" 2>/dev/null || true; holder=""; }
    [[ -z $daemon ]] || { kill "$daemon" 2>/dev/null || true; wait "$daemon" 2>/dev/null || true; daemon=""; }
}
cleanup() {
    stop_children
    rm -rf -- "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# nap SECONDS — sleep in the background and wait for it: bash runs a trap
# only once the foreground command ends, so a SIGTERM to this script during
# a foreground sleep waited out the whole measurement while the daemon ran
# on (plan 024 L10). A trapped signal interrupts `wait` at once.
nap() {
    sleep "$1" &
    napper=$!
    wait "$napper"
    napper=""
}

# The root the daemon reads: the fixture, or with --procs a scratch copy
# with the user's processes cloned until it holds at least N.
root=tests/fixtures/root-desktop
if [[ -n $procs ]]; then
    read -r total user < <(awk -F'\t' '!/^#/ && NF > 3 && ($1 == "both" || $1 == "t0") { t++; if ($4 == 1000) u++ } END { print t, u }' tests/fixtures/procs.tsv)
    clones=0
    ((procs <= total)) || clones=$(((procs - total + user - 1) / user))
    mkdir -p "$scratch/fixture"
    cp -a tests/fixtures/root-desktop "$scratch/fixture/root-desktop"
    tools/mkfixture.sh procs --out "$scratch/fixture" --clones "$clones"
    root="$scratch/fixture/root-desktop"
    n=$(find "$root/proc" -mindepth 1 -maxdepth 1 -name '[0-9]*' | wc -l)
    printf 'procs: %d processes in a scratch root (%d clones of %d user processes)\n' "$n" "$clones" "$user"
fi

# ticks PID — utime + stime of the whole process.
ticks() { awk '{ print $14 + $15 }' "/proc/$1/stat"; }
# switches PID — voluntary + involuntary context switches of every thread
# alive now. Approximate: a thread that exits between two readings takes
# its count with it, so the difference can even be negative. Printed, not
# judged.
switches() {
    cat /proc/"$1"/task/*/status 2>/dev/null |
        awk '/^(voluntary|nonvoluntary)_ctxt_switches:/ { n += $2 } END { print n + 0 }'
}

# fail MESSAGE — stop the run's children and report that it cannot measure.
fail() {
    echo "bench-idle: $*" >&2
    stop_children
    return 2
}

# measure N — one run; sets cpu (percent of one core), rss_kib and ctx.
measure() {
    local run="$scratch/run$1"
    mkdir -p "$run" && mkdir -m 700 "$run/xdg"
    local sock="$run/xdg/mirqab/daemon.sock"
    local busenv=() i
    if ((tray)); then
        dbus-daemon --session --nofork --print-address=1 >"$run/bus" 2>"$run/bus.err" &
        bus=$!
        for ((i = 0; i < 100; i++)); do
            [[ -s $run/bus ]] && break
            sleep 0.05
        done
        [[ -s $run/bus ]] || { fail "the private bus did not start"; return; }
        busenv=(DBUS_SESSION_BUS_ADDRESS="$(head -1 "$run/bus")")
        env -i "${busenv[@]}" "$watcher_bin" >"$run/watcher" 2>&1 &
        watcher=$!
    fi
    env -i PATH=/usr/bin:/bin HOME="$run" XDG_RUNTIME_DIR="$run/xdg" \
        XDG_CONFIG_HOME="$run/config" XDG_STATE_HOME="$run/state" "${busenv[@]}" \
        "$bin/mirqab" daemon --root "$root" >"$run/out" 2>"$run/err" &
    daemon=$!
    for ((i = 0; i < 100; i++)); do
        [[ -S $sock ]] && break
        kill -0 "$daemon" 2>/dev/null || { cat "$run/err" >&2; fail "the daemon exited at start"; return; }
        sleep 0.05
    done
    [[ -S $sock ]] || { fail "the daemon did not start"; return; }
    # "Window closed" is part of the measurement: no interface may use this
    # socket. Best effort: an interface that found the socket through
    # MIRQAB_SOCKET has no trace of it on its command line, but the socket
    # is new, so nothing else knows it.
    local p
    for p in $(pgrep -x mirqab-ui || true); do
        # Not a pipe: under pipefail, grep -q exiting early can make tr fail
        # with SIGPIPE and turn a match into a miss (shellcheck SC2337).
        if grep -qxF -- "$sock" < <(tr '\0' '\n' <"/proc/$p/cmdline" 2>/dev/null); then
            fail "a mirqab-ui (pid $p) is attached to $sock"
            return
        fi
    done
    if [[ -n $stream ]]; then
        local params='{"interval":2000}'
        ((live == 0)) || params='{"interval":1000,"live":true}'
        # socat reads the request from a fifo held open on fd 3, so the
        # connection lasts until the fd closes; no sleeping helper to leak.
        mkfifo "$run/sub"
        socat - "UNIX-CONNECT:$sock" <"$run/sub" >"$run/sub.out" 2>"$run/sub.err" &
        holder=$!
        exec 3>"$run/sub"
        fd_open=1
        printf '{"id":1,"method":"subscribe","stream":"%s","params":%s}\n' "$stream" "$params" >&3
    fi
    nap 5
    if ((tray)) && ! grep -q '^registered ' "$run/watcher"; then
        cat "$run/err" >&2
        fail "the tray did not register with the stand-in host"
        return
    fi
    if [[ -n $stream ]]; then
        # The subscription must have taken: socat alive, and a reply with a
        # result to request 1 (an unknown stream measures idle otherwise).
        kill -0 "$holder" 2>/dev/null || { cat "$run/sub.err" >&2; fail "socat could not hold the subscription"; return; }
        grep -q '"id":1,"result"' "$run/sub.out" ||
            { grep -m1 '"id":1' "$run/sub.out" >&2 || true; fail "the subscription to $stream was refused"; return; }
    fi
    local t0 s0 t1 s1
    t0=$(ticks "$daemon") s0=$(switches "$daemon")
    nap "$seconds"
    # A daemon that died during the minute is a failure, not an idle one.
    kill -0 "$daemon" 2>/dev/null || { fail "the daemon exited during the measurement"; return; }
    t1=$(ticks "$daemon") s1=$(switches "$daemon")
    rss_kib=$(awk '/^VmRSS:/ { print $2 }' "/proc/$daemon/status")
    # Each reading checked: on one line, only the last substitution's
    # status counts, so a failed first reading would pass unseen.
    [[ -n $t0 && -n $t1 && -n $rss_kib ]] || { fail "could not read the daemon's /proc entries"; return; }
    stop_children
    cpu=$(awk -v d=$((t1 - t0)) -v s="$seconds" -v t="$tck" 'BEGIN { printf "%.3f", d * 100 / (s * t) }')
    ctx=$((s1 - s0))
}

mib() { awk -v k="$1" 'BEGIN { printf "%.1f", k / 1024 }'; }

best_cpu="" best_rss=""
for ((n = 1; n <= runs; n++)); do
    cpu="" rss_kib="" ctx=""
    measure "$n" || exit 2
    label="no subscriber"
    # `|| true`: under inherit_errexit a false `((live))` failed the
    # substitution, and every non-live --subscribe run exited 1 unsaid.
    [[ -z $stream ]] || label="subscribed to $stream$( ((live)) && echo ' (live)' || true)"
    printf 'run %d/%d, %s: cpu %s%% of one core over %ss, rss %s MiB, %s context switches\n' \
        "$n" "$runs" "$label" "$cpu" "$seconds" "$(mib "$rss_kib")" "$ctx"
    if [[ -z $best_cpu ]] || awk -v a="$cpu" -v b="$best_cpu" 'BEGIN { exit !(a < b) }'; then
        best_cpu=$cpu best_rss=$rss_kib
    fi
done

# RSS is judged in KiB, unrounded: 14.97 MiB must not print as 15.0 and fail.
if awk -v c="$best_cpu" -v mc="$max_cpu" -v r="$best_rss" -v mr="$max_rss" \
    'BEGIN { exit !(c < mc && r < mr * 1024) }'; then
    printf 'within budget: cpu %s%% < %s%%, rss %s MiB < %s MiB\n' "$best_cpu" "$max_cpu" "$(mib "$best_rss")" "$max_rss"
else
    printf 'OVER BUDGET: cpu %s%% (budget %s%%), rss %s MiB (budget %s MiB)\n' \
        "$best_cpu" "$max_cpu" "$(mib "$best_rss")" "$max_rss" >&2
    exit 1
fi

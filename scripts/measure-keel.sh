#!/bin/bash
# measure-keel.sh: samples Keel's own resource use and writes a CSV plus a short summary.
#
# Every few seconds (5 by default) for a number of minutes (10 by default) it records:
#   - physical footprint   `footprint -p <pid>` (what Activity Monitor calls Memory); `vmmap --summary` if footprint
#                          is missing
#   - RSS and %CPU         `ps -o rss=,%cpu= -p <pid>` (ps's %CPU is a decaying average)
#   - CPU and energy       `top -l 2 -s 1 -stats pid,cpu,power -pid <pid>` (the second sample: a real 1 s delta);
#                          "energy impact" is top's POWER column, a relative score, not watts
#   - threads              `ps -M -p <pid>`
#   - open files           `lsof -n -P -p <pid>`
# and prints min / average / max footprint, average / max CPU and energy, and how much the footprint grew from the
# first quarter of the run to the last (a steady climb with nothing happening is worth a look; see
# docs/PERFORMANCE.md).
#
# macOS tools only (bash 3.2, awk, ps, top, lsof, footprint, vmmap, pgrep). Reads nothing but these numbers and
# never touches Keel's files. Run it from Terminal while Keel runs:
#
#   scripts/measure-keel.sh                     # 10 minutes, panel closed
#   scripts/measure-keel.sh --panel             # 10 minutes: closed for the first half, open for the second
#   scripts/measure-keel.sh --minutes 30 --out ~/Desktop/keel.csv
#
# Options:
#   --minutes N    how long to sample (default 10; decimals are fine, e.g. 0.5)
#   --interval S   seconds between samples (default 5)
#   --samples N    take exactly N samples instead (overrides --minutes; handy for a quick check)
#   --pid PID      measure this process (default: the running Keel, found with pgrep)
#   --out FILE     where the CSV goes (default: ./keel-measure-<date>.csv)
#   --panel        say when to open Keel's panel: closed for the first half, open for the second, and summarise
#                  the two halves separately
#   -h, --help     this text
set -u

minutes=10
interval=5
samples=""
pid=""
out=""
panel=0

usage() {
    sed -n '2,/^set -u$/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        --minutes) [ $# -ge 2 ] || { echo "--minutes needs a value" >&2; exit 2; }; minutes="$2"; shift 2 ;;
        --interval) [ $# -ge 2 ] || { echo "--interval needs a value" >&2; exit 2; }; interval="$2"; shift 2 ;;
        --samples) [ $# -ge 2 ] || { echo "--samples needs a value" >&2; exit 2; }; samples="$2"; shift 2 ;;
        --pid) [ $# -ge 2 ] || { echo "--pid needs a value" >&2; exit 2; }; pid="$2"; shift 2 ;;
        --out) [ $# -ge 2 ] || { echo "--out needs a value" >&2; exit 2; }; out="$2"; shift 2 ;;
        --panel) panel=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "measure-keel: unknown option '$1' (try --help)" >&2; exit 2 ;;
    esac
done

is_number() { printf '%s' "$1" | grep -Eq '^[0-9]+([.][0-9]+)?$'; }
is_int() { printf '%s' "$1" | grep -Eq '^[0-9]+$'; }

is_number "$minutes" || { echo "measure-keel: --minutes needs a number" >&2; exit 2; }
is_int "$interval" || { echo "measure-keel: --interval needs whole seconds" >&2; exit 2; }
if [ -n "$samples" ]; then
    is_int "$samples" && [ "$samples" -gt 0 ] || { echo "measure-keel: --samples needs a whole number above 0" >&2; exit 2; }
else
    # Samples = minutes * 60 / interval, at least 1.
    samples=$(awk -v m="$minutes" -v i="$interval" 'BEGIN { s = (i > 0) ? int(m * 60 / i) : 1; if (s < 1) s = 1; print s }')
fi

# --- Which process -----------------------------------------------------------------------------------------------

if [ -z "$pid" ]; then
    # The app's executable is called Keel (Keel.app/Contents/MacOS/Keel, or .build/.../Keel from `swift run`).
    pid=$(pgrep -x Keel 2>/dev/null | head -n 1)
fi
if [ -z "$pid" ] || ! is_int "$pid"; then
    echo "measure-keel: Keel is not running (or pass --pid <pid>)." >&2
    exit 1
fi
if ! ps -p "$pid" >/dev/null 2>&1; then
    echo "measure-keel: no process with pid $pid." >&2
    exit 1
fi

if [ -z "$out" ]; then
    out="./keel-measure-$(date +%Y%m%d-%H%M%S).csv"
fi

# --- One reading of each number ----------------------------------------------------------------------------------

# Physical footprint in bytes, from `footprint` ("Footprint: 45 MB" or "Footprint: 47185920 B"), else from vmmap
# ("Physical footprint:   45.2M"). Empty when neither works.
read_footprint() {
    local text bytes
    if command -v footprint >/dev/null 2>&1; then
        text=$(footprint -p "$1" 2>/dev/null)
        bytes=$(printf '%s\n' "$text" | awk '
            /Footprint:/ {
                v = ""
                for (i = 1; i <= NF; i++) if ($i == "Footprint:") { v = $(i + 1); u = $(i + 2); break }
                if (v == "") next
                gsub(/,/, "", v)
                m = 1
                if (u ~ /^KB/) m = 1024; else if (u ~ /^MB/) m = 1024 * 1024; else if (u ~ /^GB/) m = 1024 * 1024 * 1024
                printf "%.0f\n", v * m
                exit
            }')
    fi
    if [ -z "${bytes:-}" ] && command -v vmmap >/dev/null 2>&1; then
        text=$(vmmap --summary "$1" 2>/dev/null)
        bytes=$(printf '%s\n' "$text" | awk '
            /^Physical footprint:/ {
                v = $3; u = substr(v, length(v)); n = substr(v, 1, length(v) - 1)
                m = 1
                if (u == "K") m = 1024; else if (u == "M") m = 1024 * 1024; else if (u == "G") m = 1024 * 1024 * 1024
                else n = v
                printf "%.0f\n", n * m
                exit
            }')
    fi
    printf '%s' "${bytes:-}"
}

# "rss_kb cpu_percent" from ps.
read_ps() {
    ps -o rss=,%cpu= -p "$1" 2>/dev/null | awk 'NF >= 2 { print $1, $2; exit }'
}

# Threads: ps -M prints a header and one line per thread.
read_threads() {
    ps -M -p "$1" 2>/dev/null | awk 'NR > 1 { n++ } END { print n + 0 }'
}

# Open files and sockets: lsof prints a header and one line per descriptor (plus cwd, txt and mapped files).
read_open_files() {
    lsof -n -P -p "$1" 2>/dev/null | awk 'NR > 1 { n++ } END { print n + 0 }'
}

# "cpu power" from the LAST sample of `top -l 2` (the first sample has no delta yet). Empty fields when top fails.
read_top() {
    top -l 2 -s 1 -stats pid,cpu,power -pid "$1" 2>/dev/null \
        | awk -v pid="$1" '$1 == pid { cpu = $2; power = $3 } END { print cpu, power }'
}

# --- Sampling ----------------------------------------------------------------------------------------------------

echo "timestamp,elapsed_s,phase,footprint_bytes,rss_kb,ps_cpu_pct,top_cpu_pct,energy_impact,threads,open_files" > "$out" \
    || { echo "measure-keel: cannot write $out" >&2; exit 1; }

half=$(( (samples + 1) / 2 ))
start=$(date +%s)
total_seconds=$(( samples * interval ))
echo "Measuring Keel (pid $pid): $samples samples, one every ${interval}s (about $(( (total_seconds + 59) / 60 )) min)."
echo "Writing $out"
if [ "$panel" -eq 1 ]; then
    echo "First half: keep Keel's panel CLOSED. You will be told when to open it."
else
    echo "Leave Keel's panel closed (or run with --panel to compare open and closed)."
fi

taken=0
i=1
while [ "$i" -le "$samples" ]; do
    tick_start=$(date +%s)
    if ! ps -p "$pid" >/dev/null 2>&1; then
        echo "measure-keel: Keel (pid $pid) has quit; stopping after $taken samples." >&2
        break
    fi
    phase="closed"
    if [ "$panel" -eq 1 ] && [ "$i" -gt "$half" ]; then
        phase="open"
        if [ "$i" -eq $(( half + 1 )) ]; then
            printf '\a'
            echo ">>> Now OPEN Keel's panel (click the menu bar icon) and leave it open until the run ends."
        fi
    elif [ "$panel" -eq 0 ]; then
        phase="run"
    fi

    footprint_bytes=$(read_footprint "$pid")
    rss_kb=""; ps_cpu=""
    read -r rss_kb ps_cpu <<< "$(read_ps "$pid")"
    threads=$(read_threads "$pid")
    open_files=$(read_open_files "$pid")
    top_cpu=""; power=""
    read -r top_cpu power <<< "$(read_top "$pid")"

    now=$(date +%s)
    stamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    echo "$stamp,$(( now - start )),$phase,$footprint_bytes,$rss_kb,$ps_cpu,$top_cpu,$power,$threads,$open_files" >> "$out"
    taken=$(( taken + 1 ))
    if [ $(( i % 12 )) -eq 0 ] || [ "$i" -eq 1 ]; then
        printf '  sample %d/%d  footprint %s MB  cpu %s%%  threads %s  files %s\n' "$i" "$samples" \
            "$(awk -v b="${footprint_bytes:-0}" 'BEGIN { printf "%.1f", b / 1048576 }')" "${top_cpu:-$ps_cpu}" \
            "$threads" "$open_files"
    fi

    i=$(( i + 1 ))
    if [ "$i" -le "$samples" ]; then
        spent=$(( $(date +%s) - tick_start ))
        wait_for=$(( interval - spent ))
        [ "$wait_for" -gt 0 ] && sleep "$wait_for"
    fi
done

# --- Summary -----------------------------------------------------------------------------------------------------

summarize() {
    awk -F, -v want="$1" '
        NR == 1 { next }
        want != "" && $3 != want { next }
        {
            n++
            if ($4 != "") {
                fp = $4 / 1048576; f[++nf] = fp; fsum += fp
                if (nf == 1 || fp < fmin) fmin = fp
                if (nf == 1 || fp > fmax) fmax = fp
            }
            cpu = ($7 != "") ? $7 : $6
            if (cpu != "") { cn++; csum += cpu; if (cn == 1 || cpu + 0 > cmax) cmax = cpu + 0 }
            if ($8 != "") { pn++; psum += $8; if (pn == 1 || $8 + 0 > pmax) pmax = $8 + 0 }
            if ($9 != "") { tn++; tsum += $9; if (tn == 1 || $9 + 0 > tmax) tmax = $9 + 0 }
            if ($10 != "") { on++; osum += $10; if (on == 1 || $10 + 0 > omax) omax = $10 + 0 }
        }
        END {
            if (n == 0) { print "  (no samples)"; exit }
            printf "  samples        %d\n", n
            if (nf > 0) {
                printf "  footprint      min %.1f MB   avg %.1f MB   max %.1f MB\n", fmin, fsum / nf, fmax
                q = int(nf / 4); if (q < 1) q = 1
                for (i = 1; i <= q; i++) first += f[i]
                for (i = nf - q + 1; i <= nf; i++) last += f[i]
                growth = last / q - first / q
                printf "  growth         %+.1f MB (average of the last quarter minus the first quarter)\n", growth
                if (nf >= 8 && growth > 5 && growth > 0.1 * (first / q))
                    print "                 -> it grew by more than 5 MB and 10%: run longer, and if it keeps climbing, see docs/PERFORMANCE.md (Leaks)"
            } else {
                print "  footprint      (not available: footprint and vmmap both failed)"
            }
            if (cn > 0) printf "  CPU            avg %.2f%%   max %.1f%%\n", csum / cn, cmax
            if (pn > 0) printf "  energy impact  avg %.2f   max %.1f (top POWER; a relative score)\n", psum / pn, pmax
            if (tn > 0) printf "  threads        avg %.0f   max %d\n", tsum / tn, tmax
            if (on > 0) printf "  open files     avg %.0f   max %d\n", osum / on, omax
        }' "$out"
}

echo
echo "Keel (pid $pid): summary of $out"
if [ "$panel" -eq 1 ]; then
    echo "Panel closed (first half):"
    summarize closed
    echo "Panel open (second half):"
    summarize open
    echo "Whole run:"
    summarize ""
else
    summarize ""
fi
echo
echo "Targets to check against (docs/PERFORMANCE.md): footprint under ~60 MB, CPU under 0.5% with the panel closed and"
echo "under ~3% with it open, no steady footprint growth. Send back this summary, the CSV and what the Mac was doing."

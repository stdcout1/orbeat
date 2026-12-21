#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 || ! $2 =~ ^[1-9][0-9]*$ || $2 -lt 3 ]]; then
    echo "Usage: $0 'FRAME_PATTERN' FRAME_COUNT" >&2
    exit 2
fi

stats=$(mktemp -d)
trap 'rm -rf -- "$stats"' EXIT

rgb_filter='[rgb]format=gbrp,extractplanes=r+g+b[r][g][b];'
for channel in r g b; do
    rgb_filter+="[$channel]format=yuvj444p,signalstats,"
    rgb_filter+="metadata=print:key=lavfi.signalstats.YAVG:file=$stats/$channel[$channel-out];"
done

ffmpeg -hide_banner -loglevel error -filter_complex_threads 2 -framerate 30 -i "$1" \
    -filter_complex "[0:v]split[delta][rgb];[delta]format=yuv444p,tblend=all_mode=difference,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=$stats/delta[delta-out];${rgb_filter%;}" \
    -map '[delta-out]' -map '[r-out]' -map '[g-out]' -map '[b-out]' -f null -

for stream in delta r g b; do
    awk -F= '/^lavfi\.signalstats\.YAVG=/ { print $2 }' "$stats/$stream" > "$stats/$stream.values"
    expected=$2
    if [[ $stream == delta ]]; then
        expected=$((expected - 1))
    fi
    count=$(wc -l < "$stats/$stream.values")
    if (( count != expected )); then
        echo "Expected $expected $stream samples, got $count" >&2
        exit 1
    fi
done

median=$(sort -n "$stats/delta.values" | awk '{ x[NR] = $1 } END {print (x[int((NR+1)/2)] + x[int((NR+2)/2)]) / 2}')
status=0
awk -v median="$median" '
    $1 > max { max = $1 }
    $1 > 4 * median {
        printf "Luma spike at frame %d: %.4f > %.4f\n", NR, $1, 4 * median > "/dev/stderr"
        bad = 1
    }
    END {
        printf "Mean-luma difference: median %.4f, peak %.4f\n", median, max
        exit bad
    }
' "$stats/delta.values" || status=1

# A NaN pixel spread by bloom whites out a whole orb for a frame, so the frame's mean jumps in
# every channel at once. The palette cycles through gold and green on purpose, so judge the
# whiteness of a frame (its darkest channel mean), not any one hue.
paste "$stats/r.values" "$stats/g.values" "$stats/b.values" | awk '
    {
        white = $1
        if ($2 < white) white = $2
        if ($3 < white) white = $3
        white /= 255
        if (white > peak) peak = white
        if (white > 0.12) {
            printf "White bloom blowout at frame %d: darkest-channel mean %.5f > 0.12\n", NR - 1, white > "/dev/stderr"
            bad = 1
        }
    }
    END {
        printf "Peak darkest-channel mean (whiteness): %.5f\n", peak
        exit bad
    }
' || status=1

exit "$status"

#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:?Usage: cache.sh <config-dir>}/config.json"

expand_path() {
    local p="$1"
    p="${p/#\~/$HOME}"
    p="${p//\$\{HOME\}/$HOME}"
    p="${p//\$HOME/$HOME}"
    printf '%s' "$p"
}

wallpaper_path="$(expand_path "$(jq -r '.wallpaper_path // empty' "$CONFIG")")"
cache_path="$(expand_path "$(jq -r '.cache_path // empty' "$CONFIG")")"
cache_batch_size="$(jq -r '.cache_batch_size // 0' "$CONFIG")"

if [[ -z "$wallpaper_path" || ! -d "$wallpaper_path" ]]; then
    echo "Wallpaper path not found: $wallpaper_path" >&2
    exit 1
fi

if [[ -z "$cache_path" ]]; then
    echo "Cache path not configured." >&2
    exit 0
fi

mkdir -p "$cache_path"

# Pick ImageMagick CLI (IM7 'magick' preferred over deprecated 'convert').
if command -v magick >/dev/null 2>&1; then
    IM_CMD=(magick)
else
    IM_CMD=(convert)
fi

# Prevent each ImageMagick process from oversubscribing OpenMP threads.
export MAGICK_THREAD_LIMIT=1

cores="$(nproc 2>/dev/null || echo 4)"
if (( cache_batch_size <= 0 || cache_batch_size > cores )); then
    max_jobs="$cores"
else
    max_jobs="$cache_batch_size"
fi

active_jobs=0

while IFS= read -r -d '' img; do
    filename="${img##*/}"
    out="$cache_path/$filename"

    [[ -f "$out" ]] && continue

    (
        tmp="${out}.tmp.$$"
        if "${IM_CMD[@]}" "$img" -thumbnail x500 -strip -quality 85 "$tmp" 2>/dev/null; then
            mv -f "$tmp" "$out"
        else
            rm -f "$tmp"
        fi
    ) &

    active_jobs=$((active_jobs + 1))
    if (( active_jobs >= max_jobs )); then
        wait -n || true
        active_jobs=$((active_jobs - 1))
    fi
done < <(find "$wallpaper_path" -type f \( \
    -iname "*.jpg" -o \
    -iname "*.jpeg" -o \
    -iname "*.png" -o \
    -iname "*.webp" \
\) -print0)

wait
echo "Thumbnail generation complete."

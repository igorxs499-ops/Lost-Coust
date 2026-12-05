#!/usr/bin/env bash
set -euo pipefail

if (( $# > 1 )); then
	printf 'Uso: %s [diretório de saída existente]\n' "$0" >&2
	exit 2
fi

adb_bin="${ADB:-adb}"
if ! command -v "$adb_bin" >/dev/null; then
	printf 'ADB indisponível. Instale o Android Platform Tools ou informe ADB=/caminho/adb.\n' >&2
	exit 1
fi
if [[ "$("$adb_bin" get-state)" != device ]]; then
	printf 'Conecte e autorize um Android. Com vários aparelhos, use ANDROID_SERIAL.\n' >&2
	exit 1
fi

output_dir="$(cd -- "${1:-.}" && pwd)"
capture_dir="$(mktemp -d "$output_dir/lost-coast-perfetto-XXXXXXXX")"
remote_trace="/data/misc/perfetto-traces/${capture_dir##*/}.perfetto-trace"
local_trace="$capture_dir/lost-coast.perfetto-trace"

cleanup() {
	"$adb_bin" shell rm -f "$remote_trace" >/dev/null 2>&1 || true
	rm -f -- "$local_trace.part"
	rmdir -- "$capture_dir" 2>/dev/null || true
}
trap cleanup EXIT

printf 'Capturando 15 segundos. Jogue normalmente no Android.\n'
"$adb_bin" shell perfetto -o "$remote_trace" -t 15s sched freq idle gfx view
"$adb_bin" pull "$remote_trace" "$local_trace.part"
test -s "$local_trace.part"
mv -- "$local_trace.part" "$local_trace"
printf 'Captura salva em %s\n' "$local_trace"

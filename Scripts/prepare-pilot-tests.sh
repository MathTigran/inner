#!/bin/bash
# Add only the three known synthetic inputs to the dedicated test simulator.
# A fresh installation is fine. Never open or copy the private store.
set -euo pipefail
cd "$(dirname "$0")/.."
device=$(xcrun simctl list devices available --json | python3 -c '
import json,sys
found=[d["udid"] for entries in json.load(sys.stdin)["devices"].values() for d in entries if d["name"]=="InnerPilot" and d["state"]=="Booted"]
if len(found)!=1: sys.exit("Boot exactly one InnerPilot simulator first.")
print(found[0])')
dir="$(xcrun simctl get_app_container "$device" org.innerjournal.pilot2.Inner data)/Library/Application Support"
work=$(mktemp -d)
trap 'rm -f "$work"/{en,ru}.{aiff,m4a} "$work/legacy"; rmdir "$work"' EXIT
gzip -dc Scripts/Fixtures/legacy-v1.gz > "$work/legacy"
say -v Samantha -o "$work/en.aiff" 'Today I took a walk in the park and I felt much better.'
say -v Milena -o "$work/ru.aiff" 'Сегодня я гулял в парке и чувствовал себя намного лучше.'
for language in en ru; do
  ffmpeg -loglevel error -nostdin -i "$work/$language.aiff" -ar 22050 -ac 1 -c:a aac -b:a 48k "$work/$language.m4a"
done
mkdir -p "$dir/StrategySpeech42"
if [[ ! -e "$dir/StrategyLegacy42.store" ]]; then
  cp -n "$work/legacy" "$dir/StrategyLegacy42.store"
fi
for language in en ru; do
  if [[ ! -e "$dir/StrategySpeech42/$language.m4a" ]]; then
    cp -n "$work/$language.m4a" "$dir/StrategySpeech42/"
  fi
done
echo "Synthetic fixtures ready on $device"

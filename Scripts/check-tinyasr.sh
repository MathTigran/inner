#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$work/target}"
cargo build --manifest-path Vendor/TinyASR/Cargo.toml --release --locked --offline --features c-api --lib
swiftc -I Vendor/TinyASR.xcframework/ios-arm64/Headers Inner/Core/Transcription.swift \
  Scripts/CheckASR.swift "$CARGO_TARGET_DIR/release/libtinyasr.a" -o "$work/check"
say -v Samantha -o "$work/en.aiff" 'Today I took a walk in the park and I felt much better.'
say -v Milena -o "$work/ru.aiff" 'Сегодня я гулял в парке и чувствовал себя намного лучше.'
say -v Samantha -r 135 -o "$work/story.aiff" 'On Monday I visited the library to look for a book about gardening. The morning was quiet and I had time to sit down and think about my plans for the next few months. I wrote down a list of things I wanted to grow. There were tomatoes, carrots, and several kinds of flowers. My friend called after lunch and we talked about where to buy the seeds. It was raining outside so we stayed at home and made a pot of tea. Later we listened to music and started working on a small wooden table. By the time the sun came out we were ready to go for a walk. We followed the river for half an hour and watched the birds. On the way home we stopped at the bakery and bought some bread. For dinner we made a large bowl of soup. Tomorrow I will take the train to the mountains.'
for name in en ru story; do
  ffmpeg -loglevel error -i "$work/$name.aiff" -ar 22050 -ac 1 -b:a 48k "$work/speech-$name.m4a"
done
ffmpeg -loglevel error -stream_loop 17 -i "$work/speech-en.m4a" -c copy "$work/long.m4a"
ffmpeg -loglevel error -f lavfi -i anullsrc=r=22050:cl=mono -t 3 "$work/silence.m4a"
/usr/bin/time -l "$work/check" "$work"

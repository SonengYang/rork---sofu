#!/usr/bin/env bash
# Generates Sofu's placeholder imagery with `rork ai image` and installs it into Assets.xcassets.
# Usage: bash ios-sofu/scripts/generate-images.sh <group>   (group: hero | people | garments)
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="${TMPDIR:-/tmp}/sofu-images"
ASSETS="$ROOT/Sofu/Assets.xcassets"
mkdir -p "$STAGE"

STYLE="Editorial fashion photograph, soft overcast daylight, muted low-saturation palette, natural skin texture, 35mm film look, no text, no logo"
PERSON="the same East Asian woman in her late twenties, shoulder-length dark wavy hair tied loosely back, small gold hoop earrings"
GARMENT="Product photo of a single garment on a wooden hanger against a warm off-white plaster wall (#EDE9E2), soft window light, centered, minimal, no text, no people"

install() { # name file
  local name="$1" file="$2" dir="$ASSETS/$1.imageset"
  mkdir -p "$dir"
  cp "$file" "$dir/$name.png"
  printf '{"images":[{"filename":"%s.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}\n' "$name" > "$dir/Contents.json"
}

gen() { # name aspect prompt [ref]
  local name="$1" aspect="$2" prompt="$3" ref="${4:-}"
  local args=(--aspect-ratio "$aspect" --opaque --name "$name" -o "$STAGE/$name.png")
  [ -n "$ref" ] && args+=(-i "$ref")
  if [ -f "$ASSETS/$name.imageset/$name.png" ]; then echo "skip $name"; return; fi
  if rork ai image "${args[@]}" "$prompt" </dev/null >/dev/null 2>"$STAGE/$name.err"; then
    install "$name" "$STAGE/$name.png" && echo "ok $name"
  else
    echo "FAILED $name: $(tail -1 "$STAGE/$name.err")"
  fi
}

case "${1:-}" in
hero)
  gen outfit_commute 3:4 "$STYLE. Three-quarter length photo of $PERSON on a tree-lined Shanghai street with stone buildings, autumn. She wears a camel short trench coat open, cream fine-knit sweater, chocolate brown pleated trousers, a turquoise wool scarf, dark brown leather shoulder bag. Calm confident expression."
  ;;
people)
  REF="$STAGE/outfit_commute.png"
  gen outfit_commute_blackcoat 3:4 "$STYLE. Same woman, same street, same cream knit, brown trousers and turquoise scarf, but the camel trench is replaced by a long black wool coat. Only the coat changes." "$REF" &
  gen outfit_commute_blazer 3:4 "$STYLE. Same woman, same street, same cream knit, brown trousers and turquoise scarf, but the camel trench is replaced by a charcoal grey tailored blazer. Only the jacket changes." "$REF" &
  gen outfit_client 3:4 "$STYLE. Same woman in a bright modern office lobby, wearing a charcoal grey tailored blazer, white crisp shirt, black straight trousers, black leather loafers, black structured tote. Polished and composed." "$REF" &
  gen outfit_party 3:4 "$STYLE. Same woman in a warm cafe with evening lamps, wearing a grey crewneck sweater, straight blue jeans, camel short trench over shoulders, white leather sneakers. Relaxed." "$REF" &
  wait
  gen outfit_wedding 3:4 "$STYLE. Same woman at an outdoor garden wedding lawn, wearing a sage green silk midi dress, oatmeal long coat, low block heel shoes, small cream bag. Elegant, not all white." "$REF" &
  gen makeup_none 3:4 "$STYLE. Close-up head and shoulders portrait of the same woman, bare face with no makeup, plain cream sweater, plain warm wall background." "$REF" &
  gen makeup_commute 3:4 "$STYLE. Close-up head and shoulders portrait of the same woman with light office makeup: sheer base, groomed brows, nude pink lips. Plain warm wall background." "$REF" &
  gen makeup_date 3:4 "$STYLE. Close-up head and shoulders portrait of the same woman with soft date makeup: rosy blush, warm brown eye shadow, rose lips. Plain warm wall background." "$REF" &
  wait
  gen makeup_redlip 3:4 "$STYLE. Close-up head and shoulders portrait of the same woman with formal makeup: defined eyeliner and classic red lips. Plain warm wall background." "$REF" &
  gen makeup_weekend 3:4 "$STYLE. Close-up head and shoulders portrait of the same woman with fresh weekend makeup: dewy skin, peach cheeks, tinted lip balm. Plain warm wall background." "$REF" &
  gen tryon_boots 3:4 "$STYLE. Full-length photo of the same woman on a city street wearing dark brown leather chelsea ankle boots, straight blue jeans, cream knit sweater, camel short trench coat." "$REF" &
  gen tryon_cardigan 3:4 "$STYLE. Full-length photo of the same woman on a city street wearing an oatmeal cashmere cardigan, white shirt, black straight trousers, black loafers." "$REF" &
  wait
  gen journal_1 3:4 "$STYLE. Mirror-style casual outfit photo of the same woman indoors, grey knit and straight jeans." "$REF" &
  gen journal_2 3:4 "$STYLE. Casual outfit photo of the same woman on a street, long black coat, black trousers, turquoise scarf." "$REF" &
  gen journal_3 3:4 "$STYLE. Casual outfit photo of the same woman in a park, cream knit, brown trousers, camel trench." "$REF" &
  gen journal_4 3:4 "$STYLE. Casual outfit photo of the same woman by a window, white shirt and straight jeans, loafers." "$REF" &
  wait
  CART="Flat cartoon illustration, gentle line art, muted earthy colors, simple shapes, warm off-white background, no text"
  gen journal_1_toon 3:4 "$CART. Woman in grey knit and straight jeans." "$STAGE/journal_1.png" &
  gen journal_2_toon 3:4 "$CART. Woman in long black coat, black trousers, turquoise scarf." "$STAGE/journal_2.png" &
  gen journal_3_toon 3:4 "$CART. Woman in cream knit, brown trousers, camel trench." "$STAGE/journal_3.png" &
  gen journal_4_toon 3:4 "$CART. Woman in white shirt and straight jeans, loafers." "$STAGE/journal_4.png" &
  wait
  ;;
garments)
  i=0
  while IFS='|' read -r name desc; do
    gen "$name" 3:4 "$GARMENT. $desc" &
    i=$((i+1)); if [ $((i % 6)) -eq 0 ]; then wait; fi
  done <<'LIST'
item_trench_camel|A camel beige double-breasted short trench coat.
item_shirt_white|A crisp white button-up cotton shirt.
item_knit_grey|A mid grey wool crewneck sweater.
item_knit_cream|A cream fine-knit crewneck sweater.
item_jeans_straight|Straight-leg mid blue jeans, hanging from a clip hanger.
item_trousers_black|Black pleated straight wool trousers, hanging from a clip hanger.
item_trousers_brown|Chocolate brown pleated wide trousers, hanging from a clip hanger.
item_coat_black|A long black wool overcoat.
item_blazer_grey|A charcoal grey tailored single-breasted blazer.
item_coat_oatmeal|A long oatmeal wool wrap coat.
item_dress_sage|A sage green silk midi slip dress.
item_skirt_beige|A beige A-line midi skirt, hanging from a clip hanger.
LIST
  wait
  while IFS='|' read -r name desc; do
    gen "$name" 3:4 "$desc" &
    i=$((i+1)); if [ $((i % 6)) -eq 0 ]; then wait; fi
  done <<'LIST'
item_loafers_black|Product photo of a pair of black leather penny loafers on a warm stone plinth, warm off-white background, soft light, no text.
item_sneakers_white|Product photo of a pair of minimal white leather sneakers on a warm stone plinth, warm off-white background, soft light, no text.
item_heels_block|Product photo of a pair of nude low block heel pumps on a warm stone plinth, warm off-white background, soft light, no text.
item_tote_black|Product photo of a black structured leather tote bag on a warm stone plinth, warm off-white background, soft light, no text.
item_bag_brown|Product photo of a dark brown leather shoulder bag on a warm stone plinth, warm off-white background, soft light, no text.
item_bag_cream|Product photo of a small cream leather top-handle bag on a warm stone plinth, warm off-white background, soft light, no text.
item_scarf_turquoise|Product photo of a folded turquoise wool scarf with fringe on a warm stone plinth, warm off-white background, soft light, no text.
wish_boots_ankle|Product photo of a pair of dark brown leather chelsea ankle boots on a warm stone plinth, warm off-white background, soft light, no text.
wish_cardigan_oatmeal|Product photo of an oatmeal cashmere V-neck cardigan on a wooden hanger against a warm off-white wall, soft light, no text.
LIST
  wait
  ;;
*) echo "usage: generate-images.sh hero|people|garments"; exit 1 ;;
esac

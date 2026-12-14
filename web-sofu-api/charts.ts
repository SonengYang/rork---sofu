// Base size charts, in body measurements (cm). Brands point at these and add
// how their cut runs. Ranges are [min, max] of the body that a size fits.

export type Range = [number, number];

export type Row = {
  size: string; // international letter, or the chart's own number
  labels: Record<string, string>; // the same size in other systems: CN, IT, FR, UK, US, EU, W
  chest?: Range;
  waist?: Range;
  hips?: Range;
  shoulder?: Range;
  neck?: Range;
  foot?: Range;
};

export type Chart = {
  id: string;
  line: "women" | "men";
  category: "top" | "bottom" | "dress" | "shirt" | "suit" | "shoes";
  keys: Array<"chest" | "waist" | "hips" | "shoulder" | "neck" | "foot">;
  rows: Row[];
};

const womenTop: Row[] = [
  { size: "XXS", labels: { CN: "150/76A", IT: "36", FR: "32", UK: "4", US: "0" }, chest: [76, 80], waist: [58, 62], hips: [82, 86], shoulder: [35, 36] },
  { size: "XS", labels: { CN: "155/80A", IT: "38", FR: "34", UK: "6", US: "2" }, chest: [80, 84], waist: [62, 66], hips: [86, 90], shoulder: [36, 37] },
  { size: "S", labels: { CN: "160/84A", IT: "40", FR: "36", UK: "8", US: "4" }, chest: [84, 88], waist: [66, 70], hips: [90, 94], shoulder: [37, 38] },
  { size: "M", labels: { CN: "165/88A", IT: "42", FR: "38", UK: "10", US: "6" }, chest: [88, 92], waist: [70, 74], hips: [94, 98], shoulder: [38, 39.5] },
  { size: "L", labels: { CN: "170/92A", IT: "44", FR: "40", UK: "12", US: "8" }, chest: [92, 97], waist: [74, 79], hips: [98, 103], shoulder: [39.5, 41] },
  { size: "XL", labels: { CN: "175/96A", IT: "46", FR: "42", UK: "14", US: "10" }, chest: [97, 102], waist: [79, 84], hips: [103, 108], shoulder: [41, 42.5] },
  { size: "XXL", labels: { CN: "180/100A", IT: "48", FR: "44", UK: "16", US: "12" }, chest: [102, 108], waist: [84, 90], hips: [108, 114], shoulder: [42.5, 44] },
];

const womenBottom: Row[] = [
  { size: "24", labels: { INTL: "XXS", CN: "150/60A", IT: "36", FR: "32", W: "24" }, waist: [58, 61], hips: [82, 86] },
  { size: "25", labels: { INTL: "XS", CN: "155/62A", IT: "38", FR: "34", W: "25" }, waist: [61, 64], hips: [86, 89] },
  { size: "26", labels: { INTL: "S", CN: "160/66A", IT: "40", FR: "36", W: "26" }, waist: [64, 67], hips: [89, 92] },
  { size: "27", labels: { INTL: "S", CN: "160/68A", IT: "40", FR: "36", W: "27" }, waist: [67, 70], hips: [92, 95] },
  { size: "28", labels: { INTL: "M", CN: "165/70A", IT: "42", FR: "38", W: "28" }, waist: [70, 72], hips: [95, 97] },
  { size: "29", labels: { INTL: "M", CN: "165/72A", IT: "42", FR: "38", W: "29" }, waist: [72, 75], hips: [97, 100] },
  { size: "30", labels: { INTL: "L", CN: "170/76A", IT: "44", FR: "40", W: "30" }, waist: [75, 78], hips: [100, 103] },
  { size: "31", labels: { INTL: "L", CN: "170/78A", IT: "44", FR: "40", W: "31" }, waist: [78, 81], hips: [103, 106] },
  { size: "32", labels: { INTL: "XL", CN: "175/82A", IT: "46", FR: "42", W: "32" }, waist: [81, 85], hips: [106, 110] },
  { size: "33", labels: { INTL: "XXL", CN: "180/86A", IT: "48", FR: "44", W: "33" }, waist: [85, 89], hips: [110, 114] },
];

const menTop: Row[] = [
  { size: "XS", labels: { CN: "165/84A", IT: "44", FR: "42", UK: "34", US: "34" }, chest: [84, 88], waist: [70, 74], shoulder: [41, 42.5] },
  { size: "S", labels: { CN: "170/88A", IT: "46", FR: "44", UK: "36", US: "36" }, chest: [88, 94], waist: [74, 80], shoulder: [42.5, 44] },
  { size: "M", labels: { CN: "175/92A", IT: "48", FR: "46", UK: "38", US: "38" }, chest: [94, 100], waist: [80, 86], shoulder: [44, 45.5] },
  { size: "L", labels: { CN: "180/96A", IT: "50", FR: "48", UK: "40", US: "40" }, chest: [100, 106], waist: [86, 92], shoulder: [45.5, 47] },
  { size: "XL", labels: { CN: "185/100A", IT: "52", FR: "50", UK: "42", US: "42" }, chest: [106, 112], waist: [92, 98], shoulder: [47, 48.5] },
  { size: "XXL", labels: { CN: "190/104A", IT: "54", FR: "52", UK: "44", US: "44" }, chest: [112, 118], waist: [98, 104], shoulder: [48.5, 50] },
  { size: "3XL", labels: { CN: "195/108A", IT: "56", FR: "54", UK: "46", US: "46" }, chest: [118, 124], waist: [104, 110], shoulder: [50, 51.5] },
];

const menSuit: Row[] = [
  { size: "44", labels: { INTL: "XS", CN: "165/84A", IT: "44", UK: "34R", US: "34R" }, chest: [84, 88], waist: [72, 76], shoulder: [41, 42.5] },
  { size: "46", labels: { INTL: "S", CN: "170/88A", IT: "46", UK: "36R", US: "36R" }, chest: [88, 92], waist: [76, 80], shoulder: [42.5, 43.5] },
  { size: "48", labels: { INTL: "M", CN: "175/92A", IT: "48", UK: "38R", US: "38R" }, chest: [92, 96], waist: [80, 84], shoulder: [43.5, 44.5] },
  { size: "50", labels: { INTL: "L", CN: "175/96A", IT: "50", UK: "40R", US: "40R" }, chest: [96, 100], waist: [84, 88], shoulder: [44.5, 45.5] },
  { size: "52", labels: { INTL: "XL", CN: "180/100A", IT: "52", UK: "42R", US: "42R" }, chest: [100, 104], waist: [88, 92], shoulder: [45.5, 46.5] },
  { size: "54", labels: { INTL: "XXL", CN: "185/104A", IT: "54", UK: "44R", US: "44R" }, chest: [104, 108], waist: [92, 96], shoulder: [46.5, 47.5] },
  { size: "56", labels: { INTL: "3XL", CN: "190/108A", IT: "56", UK: "46R", US: "46R" }, chest: [108, 112], waist: [96, 100], shoulder: [47.5, 48.5] },
];

const menShirt: Row[] = [
  { size: "37", labels: { INTL: "XS", US: "14.5", UK: "14.5" }, neck: [36.5, 37.5], chest: [86, 92] },
  { size: "38", labels: { INTL: "S", US: "15", UK: "15" }, neck: [37.5, 38.5], chest: [90, 96] },
  { size: "39", labels: { INTL: "S", US: "15.5", UK: "15.5" }, neck: [38.5, 39.5], chest: [94, 100] },
  { size: "40", labels: { INTL: "M", US: "15.75", UK: "15.75" }, neck: [39.5, 40.5], chest: [98, 104] },
  { size: "41", labels: { INTL: "M", US: "16", UK: "16" }, neck: [40.5, 41.5], chest: [102, 108] },
  { size: "42", labels: { INTL: "L", US: "16.5", UK: "16.5" }, neck: [41.5, 42.5], chest: [106, 112] },
  { size: "43", labels: { INTL: "L", US: "17", UK: "17" }, neck: [42.5, 43.5], chest: [110, 116] },
  { size: "44", labels: { INTL: "XL", US: "17.5", UK: "17.5" }, neck: [43.5, 44.5], chest: [114, 120] },
  { size: "45", labels: { INTL: "XXL", US: "18", UK: "18" }, neck: [44.5, 45.5], chest: [118, 124] },
];

const menBottom: Row[] = [
  { size: "28", labels: { INTL: "XS", CN: "165/70A", IT: "42", W: "28" }, waist: [70, 73], hips: [86, 90] },
  { size: "29", labels: { INTL: "S", CN: "170/74A", IT: "44", W: "29" }, waist: [73, 76], hips: [89, 93] },
  { size: "30", labels: { INTL: "S", CN: "170/76A", IT: "44", W: "30" }, waist: [76, 79], hips: [92, 96] },
  { size: "31", labels: { INTL: "M", CN: "175/80A", IT: "46", W: "31" }, waist: [79, 81], hips: [95, 98] },
  { size: "32", labels: { INTL: "M", CN: "175/82A", IT: "48", W: "32" }, waist: [81, 84], hips: [97, 101] },
  { size: "33", labels: { INTL: "L", CN: "180/86A", IT: "50", W: "33" }, waist: [84, 86], hips: [100, 103] },
  { size: "34", labels: { INTL: "L", CN: "180/88A", IT: "50", W: "34" }, waist: [86, 89], hips: [102, 106] },
  { size: "36", labels: { INTL: "XL", CN: "185/92A", IT: "52", W: "36" }, waist: [89, 94], hips: [105, 110] },
  { size: "38", labels: { INTL: "XXL", CN: "190/98A", IT: "54", W: "38" }, waist: [94, 99], hips: [109, 114] },
  { size: "40", labels: { INTL: "3XL", CN: "195/104A", IT: "56", W: "40" }, waist: [99, 104], hips: [113, 118] },
];

// EU shoe size from foot length (Paris point): EU ≈ (foot + 1.5) × 1.5.
function shoes(line: "women" | "men", from: number, to: number, us: (eu: number) => string): Row[] {
  const rows: Row[] = [];
  for (let eu = from; eu <= to; eu++) {
    const foot = Math.round((eu / 1.5 - 1.5) * 10) / 10;
    const mm = Math.round(foot * 2) * 5; // nearest 5 mm, the Chinese size
    rows.push({
      size: String(eu),
      labels: { EU: String(eu), CN: String(mm), US: us(eu), UK: line === "women" ? String(eu - 33) : String(eu - 33.5) },
      foot: [Math.round((foot - 0.35) * 10) / 10, Math.round((foot + 0.3) * 10) / 10],
    });
  }
  return rows;
}

export const charts: Chart[] = [
  { id: "women-top", line: "women", category: "top", keys: ["chest", "shoulder"], rows: womenTop },
  { id: "women-dress", line: "women", category: "dress", keys: ["chest", "waist", "hips"], rows: womenTop },
  { id: "women-bottom", line: "women", category: "bottom", keys: ["waist", "hips"], rows: womenBottom },
  { id: "women-shoes", line: "women", category: "shoes", keys: ["foot"], rows: shoes("women", 34, 42, (eu) => String(eu - 30)) },
  { id: "men-top", line: "men", category: "top", keys: ["chest", "shoulder"], rows: menTop },
  { id: "men-shirt", line: "men", category: "shirt", keys: ["neck", "chest"], rows: menShirt },
  { id: "men-suit", line: "men", category: "suit", keys: ["chest", "shoulder"], rows: menSuit },
  { id: "men-bottom", line: "men", category: "bottom", keys: ["waist", "hips"], rows: menBottom },
  { id: "men-shoes", line: "men", category: "shoes", keys: ["foot"], rows: shoes("men", 38, 47, (eu) => String(eu - 33)) },
];

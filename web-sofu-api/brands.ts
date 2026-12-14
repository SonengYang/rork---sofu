// Brand → which base chart and label system it uses, and how its cut runs.
// runs: cm added to every size's range. Negative runs small (size up), positive runs large.
// shoeRuns: cm added to foot length ranges; negative runs small.
// Compiled from each brand's published size system and common fit notes; not a copy
// of any brand's chart. The app treats it as a starting point and says so.

export type System = "INTL" | "CN" | "IT" | "FR" | "UK" | "US" | "W" | "EU";
export type Cut = "slim" | "regular" | "loose";

export type BrandLine = {
  system: System; // label system for clothes
  bottomSystem?: System; // label system for trousers, when it differs
  runs: number;
  cut: Cut;
  note: string;
};

export type Brand = {
  id: string;
  name: string;
  aliases: string[];
  tier: "mass" | "premium" | "luxury";
  women?: BrandLine;
  men?: BrandLine;
  shoeRuns?: number;
  shoeNote?: string;
};

type L = [System, number, Cut, string, System?];
const line = ([system, runs, cut, note, bottomSystem]: L): BrandLine =>
  bottomSystem ? { system, runs, cut, note, bottomSystem } : { system, runs, cut, note };

function b(id: string, name: string, aliases: string[], tier: Brand["tier"], women: L | null, men: L | null, shoe?: [number, string]): Brand {
  const brand: Brand = { id, name, aliases, tier };
  if (women) brand.women = line(women);
  if (men) brand.men = line(men);
  if (shoe) {
    brand.shoeRuns = shoe[0];
    brand.shoeNote = shoe[1];
  }
  return brand;
}

export const brands: Brand[] = [
  // Mass market, international
  b("uniqlo", "UNIQLO", ["优衣库", "uniqlo u"], "mass", ["INTL", 0, "regular", "亚洲版型，按常穿码买基本不出错"], ["INTL", 0, "regular", "亚洲版型，按常穿码买基本不出错"]),
  b("zara", "ZARA", ["飒拉"], "mass", ["INTL", -2, "slim", "女装偏小偏窄，胸肩卡的话上一码", "EU"], ["INTL", -1, "slim", "男装略修身，肩宽的人上一码"]),
  b("hm", "H&M", ["hm", "h & m"], "mass", ["INTL", 1, "regular", "整体略宽松，夹在两码间取小"], ["INTL", 1, "regular", "整体略宽松，夹在两码间取小"]),
  b("cos", "COS", [], "premium", ["INTL", 2, "loose", "很多款式本身做得宽，想利落可以下一码"], ["INTL", 2, "loose", "很多款式本身做得宽，想利落可以下一码"]),
  b("mango", "MANGO", ["芒果"], "mass", ["INTL", -1, "slim", "略偏小，胸围在上限就上一码", "EU"], ["INTL", -1, "slim", "略偏小"]),
  b("massimodutti", "Massimo Dutti", ["麦丝玛拉迪", "md"], "premium", ["INTL", -1, "slim", "版型偏修身，西装外套肩线比较窄", "EU"], ["INTL", -1, "slim", "版型偏修身，西装按欧码选"]),
  b("arket", "ARKET", [], "premium", ["INTL", 1, "regular", "北欧版型，袖长偏长"], ["INTL", 1, "regular", "北欧版型，袖长偏长"]),
  b("otherstories", "& Other Stories", ["other stories"], "premium", ["INTL", 0, "regular", "按常穿码", "EU"], null),
  b("gap", "GAP", ["盖璞"], "mass", ["INTL", 2, "regular", "美式版型偏大，通常可以下一码"], ["INTL", 2, "regular", "美式版型偏大，通常可以下一码"]),
  b("muji", "MUJI", ["无印良品"], "mass", ["INTL", 0, "regular", "亚洲版型，偏宽松舒适"], ["INTL", 0, "regular", "亚洲版型，偏宽松舒适"]),
  b("levis", "Levi's", ["李维斯", "levis"], "mass", ["INTL", 0, "regular", "牛仔裤按腰围英寸，501 等直筒款腰头偏紧", "W"], ["INTL", 0, "regular", "牛仔裤按腰围英寸，原色款洗后会缩", "W"]),
  b("lululemon", "lululemon", ["露露乐檬", "lulu"], "premium", ["US", -1, "slim", "贴身设计，按美码，介于两码之间要看想穿多紧"], ["INTL", 0, "regular", "男装按常穿码"]),
  b("nike", "Nike", ["耐克"], "mass", ["INTL", 0, "regular", "运动服按常穿码"], ["INTL", 0, "regular", "运动服按常穿码"], [-0.3, "部分跑鞋偏窄偏小，脚宽建议大半码"]),
  b("adidas", "adidas", ["阿迪达斯", "阿迪"], "mass", ["INTL", 0, "regular", "运动服按常穿码"], ["INTL", 0, "regular", "运动服按常穿码"], [0, "多数鞋款按常穿码"]),
  b("newbalance", "New Balance", ["新百伦", "nb"], "mass", ["INTL", 0, "regular", "按常穿码"], ["INTL", 0, "regular", "按常穿码"], [0, "多数鞋款按常穿码，有宽楦可选"]),
  b("converse", "Converse", ["匡威"], "mass", null, null, [0.5, "帆布鞋普遍偏大，一般选小半码"]),
  b("vans", "Vans", ["范斯"], "mass", null, null, [0, "按常穿码，脚背高的可以大半码"]),
  b("drmartens", "Dr. Martens", ["马丁靴", "dr martens", "马汀博士"], "mass", null, null, [0.3, "只有整码，夹在两码之间取小，靠袜子调节"]),
  b("ugg", "UGG", [], "mass", null, null, [0.5, "羊毛内里会被踩实，介于两码之间选小"]),
  b("thenorthface", "The North Face", ["北面", "北脸", "tnf"], "mass", ["INTL", 1, "regular", "外套偏宽，方便叠穿"], ["INTL", 1, "regular", "外套偏宽，方便叠穿"]),
  b("arcteryx", "Arc'teryx", ["始祖鸟", "arcteryx"], "premium", ["INTL", 0, "regular", "户外版型，袖长偏长"], ["INTL", 0, "regular", "户外版型，袖长偏长"]),
  b("patagonia", "Patagonia", ["巴塔哥尼亚"], "premium", ["INTL", 1, "regular", "美式版型略宽"], ["INTL", 1, "regular", "美式版型略宽"]),
  b("carhartt", "Carhartt WIP", ["卡哈特", "carhartt"], "mass", ["INTL", 1, "loose", "工装版型宽松"], ["INTL", 1, "loose", "工装版型宽松", "W"]),
  b("stussy", "Stüssy", ["斯图西", "stussy"], "premium", ["INTL", 2, "loose", "街头版型偏大"], ["INTL", 2, "loose", "街头版型偏大"]),
  b("champion", "Champion", ["冠军"], "mass", ["INTL", 1, "regular", "美版偏大"], ["INTL", 1, "regular", "美版偏大"]),
  b("ralphlauren", "Ralph Lauren", ["拉夫劳伦", "polo ralph lauren", "polo"], "premium", ["US", 1, "regular", "美码，Custom Fit 偏修身、Classic Fit 偏宽"], ["INTL", 1, "regular", "Custom Fit 偏修身、Classic Fit 偏宽"]),
  b("tommy", "Tommy Hilfiger", ["汤米", "tommy"], "premium", ["INTL", 1, "regular", "美式版型略宽"], ["INTL", 1, "regular", "美式版型略宽"]),
  b("calvinklein", "Calvin Klein", ["ck", "卡尔文克莱恩"], "premium", ["INTL", 0, "regular", "按常穿码"], ["INTL", 0, "regular", "按常穿码"]),
  b("lacoste", "Lacoste", ["鳄鱼", "法国鳄鱼"], "premium", ["FR", 0, "regular", "Polo 衫用数字码，2 约等于 S"], ["INTL", 0, "regular", "Polo 衫用数字码：3=S、4=M、5=L"]),
  b("brooksbrothers", "Brooks Brothers", ["布克兄弟"], "premium", ["US", 0, "regular", "美码"], ["INTL", 0, "regular", "衬衫按领围，Milano 修身、Regent 合身、Madison 宽松"]),
  b("theory", "Theory", [], "premium", ["US", -1, "slim", "版型利落偏修身"], ["INTL", -1, "slim", "西装偏修身，按欧码"]),
  b("clubmonaco", "Club Monaco", [], "premium", ["US", 0, "regular", "美码"], ["INTL", 0, "regular", "按常穿码"]),
  b("hugoboss", "BOSS", ["hugo boss", "波士"], "premium", ["INTL", 0, "regular", "西装按欧码"], ["IT", 0, "regular", "西装按欧码 46–54，Slim Fit 较窄"]),
  b("apc", "A.P.C.", ["apc"], "premium", ["INTL", -1, "slim", "法国版型偏小", "W"], ["INTL", -1, "slim", "法国版型偏小，牛仔裤会撑开", "W"]),
  b("acne", "Acne Studios", ["acne"], "premium", ["FR", 2, "loose", "很多款是 oversize 设计，常规穿可以下一码"], ["IT", 2, "loose", "很多款是 oversize 设计"]),
  b("ami", "AMI Paris", ["ami", "小红心"], "premium", ["INTL", 1, "regular", "略宽松"], ["INTL", 1, "regular", "略宽松"]),
  b("kitsune", "Maison Kitsuné", ["小狐狸", "kitsune"], "premium", ["INTL", 0, "regular", "按常穿码"], ["INTL", 0, "regular", "按常穿码"]),
  b("sandro", "Sandro", [], "premium", ["FR", -1, "slim", "法码偏小，1=S、2=M、3=L"], ["INTL", -1, "slim", "法国版型偏修身"]),
  b("maje", "Maje", [], "premium", ["FR", -1, "slim", "法码偏小，1=S、2=M、3=L"], null),
  b("reformation", "Reformation", [], "premium", ["US", -1, "slim", "连衣裙腰身收得紧"], null),
  b("ganni", "GANNI", [], "premium", ["FR", 0, "regular", "按欧码"], null),
  b("toteme", "Toteme", [], "premium", ["INTL", 1, "loose", "极简宽松版型"], null),
  b("ourlegacy", "Our Legacy", [], "premium", null, ["IT", 1, "regular", "按欧码 44–52"]),
  b("lemaire", "LEMAIRE", [], "luxury", ["INTL", 2, "loose", "版型宽松，长度偏长"], ["INTL", 2, "loose", "版型宽松，长度偏长"]),
  b("beams", "BEAMS", [], "premium", ["INTL", -1, "regular", "日码偏小"], ["INTL", -1, "regular", "日码偏小，1=S、2=M、3=L"]),
  b("cdg", "Comme des Garçons", ["川久保玲", "cdg", "play"], "luxury", ["INTL", -2, "slim", "日码偏小，PLAY 系列普遍上一码"], ["INTL", -2, "slim", "日码偏小，PLAY 系列普遍上一码"]),
  b("isseymiyake", "Issey Miyake", ["三宅一生", "pleats please", "homme plisse"], "luxury", ["INTL", 2, "loose", "褶皱面料弹性大，码数宽容度高"], ["INTL", 2, "loose", "褶皱面料弹性大，码数宽容度高"]),
  b("yohji", "Yohji Yamamoto", ["山本耀司", "y-3"], "luxury", ["INTL", 2, "loose", "宽松剪裁，1–4 数字码"], ["INTL", 2, "loose", "宽松剪裁，1–4 数字码"]),
  b("sacai", "sacai", [], "luxury", ["INTL", 0, "regular", "1–4 数字码，1 约等于 S"], ["INTL", 0, "regular", "1–4 数字码"]),
  b("essentials", "Fear of God ESSENTIALS", ["essentials", "fog"], "premium", ["INTL", 4, "loose", "oversize 明显，常规穿下一到两码"], ["INTL", 4, "loose", "oversize 明显，常规穿下一到两码"]),
  b("bape", "BAPE", ["猿人头", "a bathing ape"], "premium", ["INTL", -2, "slim", "日码偏小，普遍上一码"], ["INTL", -2, "slim", "日码偏小，普遍上一码"]),
  b("stoneisland", "Stone Island", ["石头岛"], "luxury", null, ["INTL", -1, "slim", "略修身，肩宽的人上一码"]),
  b("kenzo", "KENZO", ["高田贤三"], "luxury", ["INTL", 0, "regular", "按常穿码"], ["INTL", 0, "regular", "按常穿码"]),

  // Chinese brands
  b("peacebird", "太平鸟", ["peacebird"], "mass", ["CN", 0, "regular", "国标号型，按身高胸围对"], ["CN", 0, "regular", "国标号型，按身高胸围对"]),
  b("jnby", "JNBY", ["江南布衣"], "premium", ["CN", 2, "loose", "设计感宽松版型，常规可下一码"], ["CN", 2, "loose", "宽松版型"]),
  b("exception", "例外", ["exception de mixmind"], "premium", ["INTL", 2, "loose", "宽松版型，码数宽容度高"], null),
  b("icicle", "ICICLE 之禾", ["之禾", "icicle"], "premium", ["FR", 0, "regular", "法码 34–42"], ["IT", 0, "regular", "按欧码"]),
  b("ellassay", "歌力思", ["ellassay"], "premium", ["CN", -1, "slim", "版型偏修身"], null),
  b("moco", "MO&Co.", ["moco", "摩安珂"], "mass", ["INTL", 0, "regular", "按常穿码"], null),
  b("bananain", "蕉内", ["bananain"], "mass", ["INTL", 0, "regular", "按身高体重表"], ["INTL", 0, "regular", "按身高体重表"]),
  b("bosie", "BOSIE", ["伯喜"], "mass", ["INTL", 2, "loose", "无性别宽松版型"], ["INTL", 2, "loose", "无性别宽松版型"]),
  b("semir", "森马", ["semir"], "mass", ["CN", 1, "regular", "略宽松"], ["CN", 1, "regular", "略宽松"]),
  b("metersbonwe", "美特斯邦威", ["metersbonwe", "美邦"], "mass", ["CN", 1, "regular", "略宽松"], ["CN", 1, "regular", "略宽松"]),
  b("bosideng", "波司登", ["bosideng"], "mass", ["CN", 1, "regular", "羽绒服预留了里面穿毛衣的量"], ["CN", 1, "regular", "羽绒服预留了里面穿毛衣的量"]),
  b("ochirly", "欧时力", ["ochirly"], "mass", ["CN", -1, "slim", "偏修身"], null),
  b("eifini", "伊芙丽", ["eifini"], "mass", ["CN", 0, "regular", "按常穿码"], null),
  b("veromoda", "VERO MODA", ["veromoda"], "mass", ["CN", 0, "regular", "国标号型"], null),
  b("only", "ONLY", [], "mass", ["CN", -1, "slim", "牛仔裤偏紧", "W"], null),
  b("jackjones", "JACK & JONES", ["杰克琼斯", "jack jones"], "mass", null, ["CN", 0, "regular", "国标号型"]),
  b("selected", "SELECTED", ["思莱德"], "mass", null, ["CN", -1, "slim", "略修身"]),
  b("urbanrevivo", "UR", ["urban revivo"], "mass", ["INTL", -1, "slim", "偏小，胸围在上限就上一码"], ["INTL", 0, "regular", "按常穿码"]),
  b("anta", "安踏", ["anta"], "mass", ["CN", 0, "regular", "国标号型"], ["CN", 0, "regular", "国标号型"], [0, "按常穿码"]),
  b("lining", "李宁", ["li-ning", "lining", "中国李宁"], "mass", ["CN", 0, "regular", "国标号型"], ["CN", 0, "regular", "国标号型"], [0, "按常穿码，部分篮球鞋偏窄"]),
  b("dazzle", "地素", ["dazzle"], "premium", ["INTL", -1, "slim", "偏修身"], null),
  b("marisfrolg", "玛丝菲尔", ["marisfrolg"], "premium", ["CN", 0, "regular", "按常穿码"], null),
  b("shushutong", "SHUSHU/TONG", ["shushu tong"], "premium", ["INTL", -1, "slim", "偏小，腰身收得紧"], null),
  b("erdos", "鄂尔多斯", ["erdos", "1436"], "premium", ["CN", 0, "regular", "羊绒针织按国标号型"], ["CN", 0, "regular", "羊绒针织按国标号型"]),
  b("youngor", "雅戈尔", ["youngor"], "mass", null, ["CN", 0, "regular", "衬衫按领围，西装按号型"]),
  b("heilan", "海澜之家", ["hla", "海澜"], "mass", null, ["CN", 1, "regular", "略宽松"]),
  b("viishow", "VIISHOW", ["威秀"], "mass", null, ["CN", 0, "regular", "按常穿码"]),

  // Luxury
  b("hermes", "Hermès", ["爱马仕", "hermes"], "luxury", ["FR", 0, "regular", "女装法码 34–44"], ["IT", 0, "regular", "男装欧码 44–56"], [0, "按欧码，皮鞋会随穿着变软"]),
  b("chanel", "CHANEL", ["香奈儿"], "luxury", ["FR", -1, "slim", "法码偏小，粗花呢外套肩窄"], null, [-0.3, "鞋款偏小，常需大半码"]),
  b("dior", "Dior", ["迪奥", "christian dior", "dior homme"], "luxury", ["FR", -1, "slim", "法码，腰身收得紧"], ["IT", -2, "slim", "男装偏窄，肩线收得紧"]),
  b("louisvuitton", "Louis Vuitton", ["路易威登", "lv"], "luxury", ["FR", 0, "regular", "女装法码"], ["IT", 1, "regular", "男装按欧码，近几季偏宽松"]),
  b("gucci", "Gucci", ["古驰", "古奇"], "luxury", ["IT", 0, "regular", "意码 38–48"], ["IT", 0, "regular", "意码 44–56"], [0, "意码鞋，男鞋常要小半码"]),
  b("prada", "Prada", ["普拉达"], "luxury", ["IT", -1, "slim", "意码偏修身"], ["IT", -1, "slim", "意码偏修身"], [0, "按常穿码"]),
  b("miumiu", "Miu Miu", ["缪缪"], "luxury", ["IT", -1, "slim", "意码偏小"], null, [0, "按常穿码"]),
  b("saintlaurent", "Saint Laurent", ["圣罗兰", "ysl"], "luxury", ["FR", -1, "slim", "法码，剪裁窄"], ["IT", -2, "slim", "男装很窄，夹在两码之间取大"], [0, "按常穿码"]),
  b("celine", "CELINE", ["思琳", "赛琳"], "luxury", ["FR", 0, "regular", "法码 34–42"], ["IT", -1, "slim", "男装偏窄"], [0, "按常穿码"]),
  b("loewe", "LOEWE", ["罗意威"], "luxury", ["INTL", 1, "regular", "近几季偏宽松"], ["INTL", 1, "regular", "近几季偏宽松"]),
  b("bottegaveneta", "Bottega Veneta", ["葆蝶家", "bv"], "luxury", ["IT", 0, "regular", "意码"], ["IT", 0, "regular", "意码"], [0, "按常穿码"]),
  b("balenciaga", "Balenciaga", ["巴黎世家"], "luxury", ["FR", 4, "loose", "大量 oversize 款，常规穿下一到两码"], ["INTL", 4, "loose", "大量 oversize 款，常规穿下一到两码"], [0.5, "运动鞋偏大，一般小半到一码"]),
  b("valentino", "Valentino", ["华伦天奴"], "luxury", ["IT", -1, "slim", "意码偏修身"], ["IT", -1, "slim", "意码偏修身"]),
  b("fendi", "FENDI", ["芬迪"], "luxury", ["IT", 0, "regular", "意码"], ["IT", 0, "regular", "意码"]),
  b("burberry", "Burberry", ["博柏利", "巴宝莉"], "luxury", ["UK", 1, "regular", "英码，风衣按常穿码，想叠穿再上一码"], ["INTL", 1, "regular", "风衣按常穿码"]),
  b("givenchy", "Givenchy", ["纪梵希"], "luxury", ["FR", 0, "regular", "法码"], ["INTL", 1, "regular", "卫衣 T 恤偏宽"]),
  b("mcqueen", "Alexander McQueen", ["麦昆", "mcqueen"], "luxury", ["IT", -1, "slim", "意码偏修身"], ["IT", -1, "slim", "意码偏修身"], [0.5, "厚底小白鞋偏大，一般小半码"]),
  b("moncler", "Moncler", ["盟可睐", "蒙口"], "luxury", ["INTL", -2, "slim", "0–5 数字码：1=S、2=M，偏小"], ["INTL", -2, "slim", "0–7 数字码：2=S、3=M、4=L，偏小"]),
  b("canadagoose", "Canada Goose", ["加拿大鹅"], "luxury", ["INTL", 0, "regular", "按常穿码，里面要穿厚毛衣可上一码"], ["INTL", 0, "regular", "按常穿码，里面要穿厚毛衣可上一码"]),
  b("thombrowne", "Thom Browne", ["汤姆布朗", "tb"], "luxury", ["INTL", -2, "slim", "0–5 数字码，剪裁很窄"], ["INTL", -2, "slim", "0–5 数字码：1=S、2=M、3=L，很窄"]),
  b("offwhite", "Off-White", ["off white"], "luxury", ["IT", 2, "loose", "偏宽松"], ["INTL", 3, "loose", "oversize 明显，常规穿下一码"]),
  b("maxmara", "Max Mara", ["麦丝玛拉", "maxmara"], "luxury", ["IT", 1, "regular", "大衣按意码，本身预留了叠穿量"], null),
  b("loropiana", "Loro Piana", ["诺悠翩雅"], "luxury", ["IT", 0, "regular", "意码"], ["IT", 0, "regular", "意码"]),
  b("cucinelli", "Brunello Cucinelli", ["布鲁内罗·库奇内利", "cucinelli"], "luxury", ["IT", 0, "regular", "意码"], ["IT", 0, "regular", "意码 46–56"]),
  b("therow", "The Row", [], "luxury", ["INTL", 1, "loose", "宽松版型"], ["INTL", 1, "loose", "宽松版型"]),
  b("jilsander", "Jil Sander", ["吉尔·桑达"], "luxury", ["FR", 1, "regular", "法码，略宽"], ["IT", 1, "regular", "按欧码，略宽"]),
  b("zegna", "ZEGNA", ["杰尼亚", "ermenegildo zegna"], "luxury", null, ["IT", 0, "regular", "意码 46–56，西装按胸围"]),
  b("tomford", "TOM FORD", ["汤姆福特"], "luxury", ["IT", -1, "slim", "意码偏修身"], ["IT", -1, "slim", "意码偏修身"]),
];

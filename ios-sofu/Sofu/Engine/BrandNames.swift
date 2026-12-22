import SwiftUI

/// A fixed brand dictionary for the suggestion field and for one spelling per brand.
/// 8.3: Chinese brands are written in Chinese, foreign brands in their official English form and casing
/// (UNIQLO, ZARA, Nike, adidas). Size data still comes from the SizeLibrary.
nonisolated enum BrandNames {
    nonisolated struct Brand: Sendable {
        let names: [String]
        /// The one spelling shown everywhere.
        let display: String

        init(names: [String]) {
            self.names = names
            self.display = BrandNames.officialName(names)
        }
    }

    /// Chinese brands that have a Chinese name people actually use; they are shown in Chinese.
    static let domestic: Set<String> = [
        "凯乐石", "安踏", "李宁", "特步", "361度", "匹克", "鸿星尔克", "回力", "飞跃", "伯希和", "骆驼",
        "蕉下", "蕉内", "探路者", "太平鸟", "伊芙丽", "诗凡黎", "百丽", "他她", "思加图", "千百度",
        "星期六", "红蜻蜓", "奥康", "康奈", "达芙妮", "卓诗尼", "比音勒芬", "江南布衣", "速写",
        "之禾", "鄂尔多斯", "波司登", "雪中飞", "雅鹿", "内外", "上海滩", "夏姿陈", "骆驼男装",
        "比音勒芬高尔夫", "森马", "以纯", "海澜之家", "雅戈尔", "利郎", "七匹狼", "九牧王", "报喜鸟",
        "红豆", "鸭鸭", "茵曼", "美特斯邦威", "歌力思", "欧时力", "地素", "玛丝菲尔", "例外",
    ]

    /// Official casing where the dictionary's first English spelling is not it.
    static let official: [String: String] = [
        "adidas": "adidas", "adidasoriginals": "adidas", "uniqlo": "UNIQLO", "zara": "ZARA", "puma": "PUMA",
        "asics": "ASICS", "hoka": "HOKA", "lululemon": "lululemon", "fila": "FILA", "gap": "GAP", "mango": "MANGO",
        "muji": "MUJI", "cos": "COS", "hm": "H&M", "h&m": "H&M", "levi's": "Levi's", "levis": "Levi's",
        "ganni": "GANNI", "sacai": "sacai", "kenzo": "KENZO", "otherstories": "& Other Stories",
        "&otherstories": "& Other Stories", "urban": "UR", "urbanrevivo": "UR", "ur": "UR", "lily": "LILY",
        "mo&co.": "MO&Co.", "edition": "EDITION", "moco": "MOCO", "on": "On", "onrunning": "On",
        "dr.martens": "Dr. Martens", "ugg": "UGG", "ecco": "ECCO", "tumi": "TUMI", "porter": "PORTER",
        "hugoboss": "BOSS", "boss": "BOSS", "lemaire": "LEMAIRE", "therow": "The Row", "ubras": "Ubras",
        "less": "LESS", "croquis": "CROQUIS", "descente": "DESCENTE", "aigle": "AIGLE", "kailas": "凯乐石",
        "icicle之禾": "之禾", "icicle": "之禾", "jnby": "江南布衣", "bosie": "BOSIE", "shushu/tong": "SHUSHU/TONG",
    ]

    static func key(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{3000}", with: "")
            .replacingOccurrences(of: "’", with: "'")
    }

    private static func isChinese(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    /// Chinese name for a Chinese brand, else the official English spelling.
    static func officialName(_ names: [String]) -> String {
        if let cn = names.first(where: { domestic.contains($0) }) { return cn }
        for n in names { if let o = official[key(n)] { return o } }
        if let en = names.first(where: { !isChinese($0) && !$0.isEmpty }) { return en }
        return names[0]
    }

    private static let table: [String: String] = {
        var map: [String: String] = [:]
        // The size library already uses official spellings; it is checked last so the dictionary's rules win.
        for b in BrandLibrary.bundledBrands {
            for n in [b.name] + b.aliases where !n.isEmpty { map[key(n)] = official[key(b.name)] ?? b.name }
        }
        for b in all {
            for n in b.names where !n.isEmpty { map[key(n)] = b.display }
        }
        return map
    }()

    /// The one spelling for `raw`, or nil when it is empty. `known` are the brands already in the wardrobe:
    /// a brand in no dictionary keeps the spelling it was first written with.
    static func canonical(_ raw: String?, known: [String] = []) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        while s.contains("  ") { s = s.replacingOccurrences(of: "  ", with: " ") }
        let k = key(s)
        if let hit = table[k] { return hit }
        if let first = known.first(where: { key($0) == k }) { return first }
        return s
    }

    /// Rewrites every brand in place so the same brand is written one way.
    static func normalize(_ items: inout [Item]) {
        var seen: [String] = []
        for i in items.indices {
            let c = canonical(items[i].brand, known: seen)
            items[i].brand = c
            if let c, !seen.contains(c) { seen.append(c) }
        }
    }

    // canonical 中文名 + 英文/别名，匹配时不区分大小写和空格。
    static let all: [Brand] = [
        // 奢侈
        ["路易威登", "LV", "Louis Vuitton"], ["古驰", "Gucci"], ["香奈儿", "Chanel"], ["爱马仕", "Hermès", "Hermes"],
        ["迪奥", "Dior"], ["普拉达", "Prada"], ["缪缪", "Miu Miu"], ["思琳", "赛琳", "Celine"],
        ["圣罗兰", "YSL", "Saint Laurent"], ["芬迪", "Fendi"], ["罗意威", "Loewe"], ["巴黎世家", "Balenciaga"],
        ["亚历山大麦昆", "麦昆", "Alexander McQueen"], ["博柏利", "Burberry"], ["华伦天奴", "Valentino"],
        ["范思哲", "Versace"], ["阿玛尼", "Giorgio Armani", "Emporio Armani"], ["杜嘉班纳", "Dolce & Gabbana", "D&G"],
        ["纪梵希", "Givenchy"], ["蒂芙尼", "Tiffany & Co.", "Tiffany"], ["卡地亚", "Cartier"], ["宝格丽", "Bvlgari"],
        ["盟可睐", "Moncler"], ["葆蝶家", "Bottega Veneta", "BV"], ["汤丽柏琦", "Tory Burch"],
        ["洛罗皮亚纳", "Loro Piana"], ["杰尼亚", "Zegna"], ["汤姆福特", "Tom Ford"], ["艾绰", "Etro"],
        ["贝尔斯塔夫", "Belstaff"], ["德尔沃", "Delvaux"], ["戈雅", "Goyard"], ["勒梅尔", "LEMAIRE"], ["The Row"],
        ["布里奥尼", "Brioni"], ["圣罗兰左岸", "Saint Laurent Paris"],
        // 轻奢 / 设计师
        ["蔻驰", "Coach"], ["迈克高仕", "Michael Kors", "MK"], ["凯特丝蓓", "Kate Spade"], ["汤米希尔费格", "Tommy Hilfiger"],
        ["拉夫劳伦", "Ralph Lauren", "Polo Ralph Lauren"], ["卡文克莱", "Calvin Klein", "CK"], ["盖斯", "GUESS"],
        ["珑骧", "Longchamp"], ["玛杰拉", "Maison Margiela", "Margiela"], ["艾克妮", "Acne Studios", "Acne"],
        ["奥福怀特", "Off-White"], ["雅克慕斯", "Jacquemus"], ["莫斯奇诺", "MOSCHINO"], ["伊莎贝尔玛兰", "Isabel Marant"],
        ["巴利", "Bally"], ["菲拉格慕", "Ferragamo", "Salvatore Ferragamo"], ["托德斯", "Tod's", "TOD'S"],
        ["周仰杰", "Jimmy Choo"], ["马诺洛", "Manolo Blahnik"], ["罗杰维维亚", "Roger Vivier"],
        ["斯图尔特韦茨曼", "Stuart Weitzman"], ["亚历山大王", "Alexander Wang"], ["小脏鞋", "Golden Goose"],
        ["雨果博斯", "Hugo Boss", "BOSS"], ["阿玛尼 Exchange", "Armani Exchange", "AX"], ["斯黛拉", "Stella McCartney"],
        ["桑德丽", "Sandro"], ["玛伊", "Maje"], ["芭诗", "Ba&sh"], ["塞扎纳", "Sézane", "Sezane"],
        ["瑞弗曼", "Reformation"], ["甘尼", "Ganni"], ["图特姆", "Totême", "Toteme"], ["艾肯", "ARKET"],
        [" other stories", "& Other Stories"], ["艾梵琳", "Everlane"], ["马西莫杜蒂", "Massimo Dutti"],
        // 运动 / 户外
        ["耐克", "Nike", "NIKE"], ["阿迪达斯", "Adidas", "三叶草", "Adidas Originals"], ["彪马", "Puma", "PUMA"],
        ["新百伦", "New Balance", "NB"], ["亚瑟士", "Asics", "ASICS"], ["索康尼", "Saucony"], ["布鲁克斯", "Brooks"],
        ["昂跑", "On", "On Running"], ["霍卡", "Hoka", "HOKA"], ["萨洛蒙", "Salomon"],
        ["始祖鸟", "Arc'teryx"], ["北面", "The North Face", "TNF"], ["哥伦比亚", "Columbia"],
        ["巴塔哥尼亚", "Patagonia"], ["土拨鼠", "Marmot"], ["猛犸象", "Mammut"], ["凯乐石", "KAILAS"],
        ["迪卡侬", "Decathlon"], ["安德玛", "Under Armour", "UA"], ["锐步", "Reebok"], ["匡威", "Converse"],
        ["范斯", "Vans", "万斯"], ["卡帕", "Kappa"], ["安踏", "ANTA"], ["李宁", "Li-Ning", "LN"], ["特步", "Xtep"],
        ["361度", "361°"], ["匹克", "PEAK"], ["鸿星尔克", "ERKE"], ["回力", "Warrior"], ["飞跃", "Feiyue"],
        ["露露乐蒙", "Lululemon", "lululemon"], ["迪桑特", "Descente", "DESCENTE"], ["鬼冢虎", "Onitsuka Tiger"],
        ["美津浓", "Mizuno"], ["乐卡克", "Le coq sportif"], ["斐乐", "Fila", "FILA"], ["艾高", "AIGLE"],
        ["斯凯奇", "Skechers"], ["海丽汉森", "Helly Hansen"], ["诺德威", "Norrøna", "Norrna"], [" Klattermusen", "攀山鼠"],
        ["伯希和", "Pelliot"], ["骆驼", "CAMEL"], ["蕉下", "Beneunder"], ["蕉内", "Bananain"], ["探路者", "Toread"],
        // 快时尚 / 基础
        ["优衣库", "Uniqlo", "UNIQLO"], ["无印良品", "MUJI"], ["飒拉", "Zara", "ZARA"], ["海恩斯莫里斯", "H&M", "HM"],
        ["科斯", "COS"], ["盖璞", "GAP", "Gap"], ["老海军", "Old Navy"], ["霍利斯特", "Hollister"],
        ["阿贝克隆比", "Abercrombie & Fitch", "AF"], [" Urban", "Urban Revivo", "UR"], ["曼戈", "Mango"],
        ["巴适卡", "Bershka"], ["普尔贝尔", "Pull&Bear"], ["斯特拉迪瓦里斯", "Stradivarius"],
        ["太平鸟", "PEACEBIRD"], ["丽丽", "LILY", "LILY商务女装"], ["伊芙丽", "EIFINI"], ["诗凡黎", "SEIFINI"],
        ["摩安珂", "MO&Co."], ["艾迪雪", "Edition"], ["慕托", "MOCO"], ["基本款", "Robbi", "Robbi.tech"],
        // 牛仔
        ["李维斯", "Levi's", "Levis"], ["李牌", "Lee"], ["威格", "Wrangler"], ["爱德恩", "EDWIN"],
        ["努迪牛仔", "Nudie Jeans"], ["G星", "G-Star RAW", "G-Star"], [" Citizens of Humanity", "公民"],
        // 鞋履
        ["马汀博士", "Dr. Martens", "马丁博士"], ["其乐", "Clarks"], ["爱步", "ECCO"], ["健乐士", "Geox"],
        ["添柏岚", "Timberland", "踢不烂"], ["卡特", "CAT", "Caterpillar"], ["帕拉丁", "Palladium"],
        ["勃肯", "Birkenstock", "博肯"], ["卡骆驰", "Crocs", "洞洞鞋"], ["雪地靴", "UGG"],
        ["月之靴", "Moon Boot"], ["山图尼", "Santoni"], ["切奇", "Church's"], ["约翰洛布", "John Lobb"],
        ["爱德华格林", "Edward Green"], ["克罗基特琼斯", "Crockett & Jones"], ["奥登", "Alden"],
        ["艾伦埃蒙兹", "Allen Edmonds"], ["红翼", "Red Wing"], ["帕拉布特", "Paraboot"],
        ["百丽", "Belle", "BELLE"], ["他她", "Tata"], ["思加图", "STACCATO", "思嘉图"], ["千百度", "Cbanner"],
        ["星期六", "ST&SAT"], ["红蜻蜓", "Red Dragonfly"], ["奥康", "Aokang"], ["康奈", "Kangnai"],
        ["达芙妮", "Daphne"], ["卓诗尼", "Josiny"], ["妙丽", "Millie's"], ["史蒂夫马登", "Steve Madden"],
        ["萨姆艾德曼", "Sam Edelman"], ["肯尼斯科尔", "Kenneth Cole"], ["阿希", "ASH"],
        // 包袋 / 配饰 / 腕表 / 眼镜
        ["新秀丽", "Samsonite"], ["日默瓦", "Rimowa"], ["途明", "TUMI"], ["艾薇", "Away"],
        ["北极狐", "Fjällräven", "Fjallraven"], ["赫歇尔", "Herschel"], ["杰斯伯", "JanSport"], ["依斯柏", "Eastpak"],
        ["丹尼尔惠灵顿", "Daniel Wellington", "DW"], ["卡西欧", "Casio"], ["精工", "Seiko"], ["西铁城", "Citizen"],
        ["浪琴", "Longines"], ["欧米茄", "OMEGA"], ["劳力士", "Rolex"], ["天梭", "Tissot"], ["百年灵", "Breitling"],
        ["万国", "IWC"], ["沛纳海", "Panerai"], ["积家", "Jaeger-LeCoultre"], ["雷达", "Rado"],
        ["雷朋", "Ray-Ban", "RayBan"], ["奥克利", "Oakley", "欧克利"], ["金斯曼", "Gentle Monster", "GM"],
        ["潘多拉", "Pandora"], ["施华洛世奇", "Swarovski"], ["APM Monaco", "APM"], ["梅儒瑞", "Mejuri"],
        ["西太后", "Vivienne Westwood"], ["波米雷特", "Morellato"],
        // 日韩 / 北欧
        ["川久保玲", "Comme des Garçons", "CDG"], ["三宅一生", "Issey Miyake"], ["山本耀司", "Yohji Yamamoto"],
        ["高田贤三", "KENZO", "凯卓"], ["比音勒芬", "Biemlofoy", "Biem.L.Fdlkk"], ["北村", "BEAMS"],
        ["联合箭", "United Arrows"], ["纳纳米卡", "Nanamica"], ["卡皮塔尔", "Kapital"], ["维斯维姆", "Visvim"],
        ["吉田包", "PORTER"], ["萨凯", "Sacai"], ["安德空", "Undercover"], ["达布尔", "WTAPS"],
        ["近邻", "Neighborhood"], ["安布什", "Ambush"], ["安德森贝尔", "Andersson Bell"],
        ["迪斯内弗瑞", "Thisisneverthat"], ["奥利加米", "Our Legacy"], ["菲利帕K", "Filippa K"],
        ["斯坦古雅", "Stine Goya"], ["鲍姆马德加滕", "Baum und Pferdgarten"], ["雷恩斯", "Rains"],
        ["泰克拉", "Tekla"], ["奥衣", "Open YY"],
        // 国产 / 设计师
        ["江南布衣", "JNBY"], ["速写", "CROQUIS"], ["秦米", "LESS"], ["之禾", "ICICLE"],
        ["鄂尔多斯", "ERDOS", "1436"], ["波司登", "Bosideng"], ["雪中飞", "Snow Flying"], ["雅鹿", "YALU"],
        ["内外", "NEIWAI"], ["有棵树", "Ubras sister", "有棵树USTREES"], ["乌布拉斯", "Ubras"],
        ["上海滩", "SHANGHAI TANG"], ["夏姿陈", "SHIATZY CHEN"], ["王大仁之母", "Uma Wang"],
        ["叔叔腾", "Shushu/Tong"], ["马尔晨", "Marchen"], ["王雨涵", "YUHAN WANG"], ["徐智", "XU ZHI"],
        ["短句", "Short Sentence"], ["似我", "Comme Moi"], ["玛雅", "MAIA ACTIVE"], ["粒子狂热", "Particle Fever"],
        ["伯希", "bosie"], ["咆哮野兽", "Roaringwild"], ["随机事件", "Randomevent"], ["融化悲伤", "Melting Sadness"],
        ["上官喆", "SANKUANZ"], ["陈安琪", "Angel Chen"], ["苏珊方", "Susan Fang"], ["斯达福力", "STAFFONLY"],
        ["比音勒芬高尔夫", "Biemlofoy Golf"], ["骆驼男装", "CAMEL"],
    ].map { Brand(names: $0.map { $0.trimmingCharacters(in: .whitespaces) }) }

    /// Brands worth showing for the typed text. `recognized` (what the AI saw) always comes first.
    static func suggest(_ query: String, recognized: String? = nil, limit: Int = 8) -> [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let key = q.replacingOccurrences(of: " ", with: "")
        guard !key.isEmpty else { return [] }
        var seen = Set<String>()
        var picks: [(String, Int)] = []
        func push(_ name: String, _ rank: Int) {
            guard !seen.contains(name) else { return }
            seen.insert(name)
            picks.append((name, rank))
        }
        if let recognized, !recognized.isEmpty {
            for b in all where b.names.contains(where: { $0.lowercased() == recognized.lowercased() }) {
                push(b.display, 0)
            }
            push(recognized, 0)
        }
        for b in all {
            for (i, n) in b.names.enumerated() {
                let k = n.lowercased().replacingOccurrences(of: " ", with: "")
                if k == key || k.hasPrefix(key) {
                    push(b.display, 1 + i)
                    break
                }
            }
        }
        for b in all {
            if seen.contains(b.display) { continue }
            for n in b.names {
                let k = n.lowercased().replacingOccurrences(of: " ", with: "")
                if k.count >= 2, key.contains(k) {
                    push(b.display, 10)
                    break
                }
            }
        }
        return picks.sorted { $0.1 < $1.1 }.map(\.0).prefix(limit).map { $0 }
    }
}

/// A brand input with live suggestions from the dictionary.
struct BrandField: View {
    var placeholder: String = "自己填"
    var showWhenIdle = false
    var onPick: ((String) -> Void)? = nil
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(placeholder, text: $text)
                .font(.system(size: 16))
                .submitLabel(.done)
                .focused($focused)
            let tips = BrandNames.suggest(text)
            if (focused || showWhenIdle), !tips.isEmpty, text != tips.first {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(tips, id: \.self) { tip in
                        Button {
                            text = tip
                            focused = false
                            onPick?(tip)
                        } label: {
                            HStack {
                                Text(tip).font(.system(size: 15)).foregroundStyle(Palette.ink)
                                Spacer()
                                Image(systemName: "arrow.up.left").font(.system(size: 12)).foregroundStyle(Palette.secondary)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if tip != tips.last {
                            Rectangle().fill(Palette.hairline).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.2), value: text)
    }
}

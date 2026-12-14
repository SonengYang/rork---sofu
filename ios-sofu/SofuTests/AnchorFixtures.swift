import Foundation
@testable import Sofu

/// 测试专用锚点：旧 26 条按任务一的新结构（slots）转写，只给推荐流程测试用，不进 App 和后台。
enum AnchorFixtures {
    static func all() -> [InspirationAnchor] {
        AnchorLibrary.decode(Data(json.utf8))
    }

    static let json = #"""
[
 {
  "id": "look_01",
  "anchorHash": "e5c2576ff1ad",
  "gender": null,
  "category": "轻熟通勤",
  "scene": [
   "通勤",
   "会议"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "linear",
   "density": "minimal",
   "colorStrategy": "analogous",
   "materialTendency": "structured"
  },
  "slots": [
   {
    "slot": "top",
    "type": "挺括白衬衫",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "卡其高腰阔腿裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "黑色尖头低跟鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bag",
    "type": "棕色小挎包",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "利落剪裁，用基础款穿出高级感，职场不失松弛。"
 },
 {
  "id": "look_02",
  "anchorHash": "6e5efb5670ed",
  "gender": null,
  "category": "老钱静奢",
  "scene": [
   "高级商务",
   "晚宴"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "linear",
   "density": "minimal",
   "colorStrategy": "monochrome",
   "materialTendency": "drapey"
  },
  "slots": [
   {
    "slot": "top",
    "type": "亚麻衬衫",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "米白色高腰西裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "棕色麂皮乐福鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "银色手表",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "面料比Logo更会说话，整体温润高级。"
 },
 {
  "id": "look_03",
  "anchorHash": "9b7ba1651e4e",
  "gender": null,
  "category": "法式浪漫",
  "scene": [
   "约会",
   "出游"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "curved",
   "density": "moderate",
   "colorStrategy": "analogous",
   "materialTendency": "drapey"
  },
  "slots": [
   {
    "slot": "dress",
    "type": "碎花连衣长裙",
    "color": "",
    "fit": ""
   },
   {
    "slot": "top",
    "type": "温柔针织开衫（披肩搭法）",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "玛丽珍鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bag",
    "type": "草编包",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "法式氛围满满，短款开衫提升视觉重心。"
 },
 {
  "id": "look_04",
  "anchorHash": "8a24565213bc",
  "gender": null,
  "category": "美式街头",
  "scene": [
   "休闲",
   "出街"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "organic",
   "density": "moderate",
   "colorStrategy": "contrast",
   "materialTendency": "glossy"
  },
  "slots": [
   {
    "slot": "outer",
    "type": "深棕色皮夹克",
    "color": "",
    "fit": ""
   },
   {
    "slot": "top",
    "type": "黑色修身打底",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "蓝色直筒牛仔裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "黑色短靴",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "复古又有个性，冷酷街头风。"
 },
 {
  "id": "look_05",
  "anchorHash": "857cf8d0cd46",
  "gender": null,
  "category": "日系Cityboy",
  "scene": [
   "日常",
   "上课"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "organic",
   "density": "moderate",
   "colorStrategy": "low_saturation",
   "materialTendency": "matte"
  },
  "slots": [
   {
    "slot": "top",
    "type": "宽松工装衬衫",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "军绿色阔腿工装裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "复古帆布鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "棒球帽",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "随性慵懒，对微胖身材极度包容。"
 },
 {
  "id": "look_06",
  "anchorHash": "da16d599f688",
  "gender": null,
  "category": "韩系温柔",
  "scene": [
   "约会",
   "咖啡店"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "curved",
   "density": "minimal",
   "colorStrategy": "analogous",
   "materialTendency": "soft"
  },
  "slots": [
   {
    "slot": "top",
    "type": "棕色半拉链针织衫",
    "color": "",
    "fit": ""
   },
   {
    "slot": "top",
    "type": "白色内搭",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "米色宽松长裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "棕色麂皮乐福鞋",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "干净又很有秋天的氛围感，温柔约会首选。"
 },
 {
  "id": "look_07",
  "anchorHash": "e03cc88d00e3",
  "gender": null,
  "category": "元气运动",
  "scene": [
   "运动",
   "周末"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "organic",
   "density": "minimal",
   "colorStrategy": "contrast",
   "materialTendency": "matte"
  },
  "slots": [
   {
    "slot": "top",
    "type": "宽松卫衣",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "黑色运动束脚裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "运动鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bag",
    "type": "斜挎包",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "活力减龄，适合长时间行走或户外活动。"
 },
 {
  "id": "look_08",
  "anchorHash": "9852157fb2b1",
  "gender": null,
  "category": "复古学院",
  "scene": [
   "日常",
   "休闲"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "structured",
   "density": "moderate",
   "colorStrategy": "contrast",
   "materialTendency": "structured"
  },
  "slots": [
   {
    "slot": "top",
    "type": "藏蓝卫衣",
    "color": "",
    "fit": ""
   },
   {
    "slot": "top",
    "type": "白衬衫叠穿",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "百褶短裙",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "乐福鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "中筒袜",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "学院气质，露一点白边层次分明。"
 },
 {
  "id": "look_09",
  "anchorHash": "19f4eb5023a0",
  "gender": null,
  "category": "知识分子",
  "scene": [
   "通勤",
   "逛展"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "linear",
   "density": "moderate",
   "colorStrategy": "analogous",
   "materialTendency": "structured"
  },
  "slots": [
   {
    "slot": "top",
    "type": "条纹衬衫",
    "color": "",
    "fit": ""
   },
   {
    "slot": "top",
    "type": "灰色V领开衫",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "深灰西装裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "黑色乐福鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "丝巾点缀",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "气质斯文，丝巾或眼镜是灵魂。"
 },
 {
  "id": "look_10",
  "anchorHash": "3bf8fa6a83f6",
  "gender": null,
  "category": "温柔气质",
  "scene": [
   "约会",
   "通勤"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "curved",
   "density": "minimal",
   "colorStrategy": "monochrome",
   "materialTendency": "drapey"
  },
  "slots": [
   {
    "slot": "top",
    "type": "灰毛衣",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "银灰缎面半裙",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "黑色短靴",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bag",
    "type": "黑色腋下包",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "同色搭配，靠针织与缎面的材质对比制造层次。"
 },
 {
  "id": "look_11",
  "anchorHash": "6992c37f4971",
  "gender": null,
  "category": "极简松弛",
  "scene": [
   "休闲",
   "旅行"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "organic",
   "density": "minimal",
   "colorStrategy": "low_saturation",
   "materialTendency": "matte"
  },
  "slots": [
   {
    "slot": "outer",
    "type": "卡其风衣",
    "color": "",
    "fit": ""
   },
   {
    "slot": "top",
    "type": "白T恤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "浅蓝直筒牛仔裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "运动鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bag",
    "type": "帆布包",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "不费力的日常穿搭，舒适且抗造。"
 },
 {
  "id": "look_12",
  "anchorHash": "c7f22a510d97",
  "gender": null,
  "category": "时髦个性",
  "scene": [
   "聚会",
   "出街"
  ],
  "bodyType": null,
  "designParams": {
   "formality": "geometric",
   "density": "minimal",
   "colorStrategy": "contrast",
   "materialTendency": "glossy"
  },
  "slots": [
   {
    "slot": "top",
    "type": "黑色高领针织",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "黑色皮裙",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "马丁靴",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bag",
    "type": "银色链条包",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "皮衣与银色配饰的碰撞，酷飒有个性。"
 },
 {
  "id": "anchor_d01",
  "anchorHash": "0b675610df13",
  "gender": "female",
  "category": "圆脸修饰",
  "scene": [
   "通用"
  ],
  "bodyType": [
   "圆脸"
  ],
  "designParams": {
   "formality": "curved",
   "density": "minimal",
   "colorStrategy": "any",
   "materialTendency": "any"
  },
  "slots": [
   {
    "slot": "top",
    "type": "V领上衣",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "长耳环",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "圆脸不要戴正圆大耳环，会显脸更圆。必须选长线条或纵向延伸的耳饰，搭配V领，拉长脸型效果极佳。"
 },
 {
  "id": "anchor_d02",
  "anchorHash": "9c6209b9e151",
  "gender": "female",
  "category": "女士领口配色",
  "scene": [
   "通用"
  ],
  "bodyType": [
   "通用"
  ],
  "designParams": {
   "formality": "any",
   "density": "any",
   "colorStrategy": "contrast",
   "materialTendency": "any"
  },
  "slots": [
   {
    "slot": "top",
    "type": "白色衬衫",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "珍珠项链",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "口诀：白上衣配银色饰品，黑上衣配金色饰品。穿衬衫时配珍珠是最高级的穿法，温润知性。"
 },
 {
  "id": "anchor_d03",
  "anchorHash": "882568760e2c",
  "gender": "female",
  "category": "纯色/小黑裙",
  "scene": [
   "晚宴",
   "聚会"
  ],
  "bodyType": [
   "通用"
  ],
  "designParams": {
   "formality": "linear",
   "density": "minimal",
   "colorStrategy": "monochrome",
   "materialTendency": "glossy"
  },
  "slots": [
   {
    "slot": "dress",
    "type": "黑色连衣裙",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "金属耳环",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "简单穿搭里，留一件不规则或闪亮的配饰做主角。穿小黑裙配金属耳环，耳饰抢眼时，项链做减法（留白）。"
 },
 {
  "id": "anchor_d04",
  "anchorHash": "471fc7ebcc11",
  "gender": "female",
  "category": "牛仔反差感",
  "scene": [
   "休闲",
   "法式"
  ],
  "bodyType": [
   "通用"
  ],
  "designParams": {
   "formality": "organic",
   "density": "moderate",
   "colorStrategy": "analogous",
   "materialTendency": "structured"
  },
  "slots": [
   {
    "slot": "top",
    "type": "牛仔外套",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "珍珠项链",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "牛仔的粗犷加上巴洛克珍珠的温润，利用材质的反差制造高级感，松弛又复古。"
 },
 {
  "id": "anchor_d05",
  "anchorHash": "3bff9682397f",
  "gender": "female",
  "category": "手部首饰叠戴",
  "scene": [
   "通用"
  ],
  "bodyType": [
   "小短手",
   "细长手"
  ],
  "designParams": {
   "formality": "any",
   "density": "any",
   "colorStrategy": "any",
   "materialTendency": "any"
  },
  "slots": [
   {
    "slot": "accessory",
    "type": "戒指",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "小短手推荐平行间隔叠戴（显长）或正三角叠戴；长手推荐垂直叠戴。双手有配饰时，每只手只选一类（指或腕），单手戴时也要有主次。"
 },
 {
  "id": "anchor_m06",
  "anchorHash": "8b1ec7d7e01c",
  "gender": "male",
  "category": "男士项链口诀T恤",
  "scene": [
   "休闲",
   "街头"
  ],
  "bodyType": [
   "通用"
  ],
  "designParams": {
   "formality": "organic",
   "density": "minimal",
   "colorStrategy": "any",
   "materialTendency": "matte"
  },
  "slots": [
   {
    "slot": "top",
    "type": "T恤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "银项链",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "穿T恤或卫衣时，领口容易空。必须戴细链或银项链填补空白，立刻增加精致感。"
 },
 {
  "id": "anchor_m07",
  "anchorHash": "a99139f9d8e0",
  "gender": "male",
  "category": "男士项链口诀高领",
  "scene": [
   "秋冬",
   "约会"
  ],
  "bodyType": [
   "通用"
  ],
  "designParams": {
   "formality": "curved",
   "density": "minimal",
   "colorStrategy": "monochrome",
   "materialTendency": "soft"
  },
  "slots": [
   {
    "slot": "top",
    "type": "高领毛衣",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "吊坠项链",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "穿高领必须要戴长吊坠，打破沉闷拉长脖子。穿Polo衫可戴小吊牌。穿衬衫/西装可戴短链或细链。"
 },
 {
  "id": "anchor_m08",
  "anchorHash": "302436930d77",
  "gender": "male",
  "category": "男士鞋包呼应",
  "scene": [
   "通勤",
   "正式"
  ],
  "bodyType": [
   "通用"
  ],
  "designParams": {
   "formality": "linear",
   "density": "minimal",
   "colorStrategy": "monochrome",
   "materialTendency": "structured"
  },
  "slots": [
   {
    "slot": "top",
    "type": "衬衫",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "西裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "皮鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "皮带、包、表带",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "男士质感的终极秘密：鞋子、皮带、包、表带颜色必须同色系。如果鞋是棕色，表带也要是棕色。"
 },
 {
  "id": "anchor_m09",
  "anchorHash": "ebc371dd7e84",
  "gender": "male",
  "category": "男士裤鞋量感",
  "scene": [
   "通用"
  ],
  "bodyType": [
   "通用"
  ],
  "designParams": {
   "formality": "any",
   "density": "any",
   "colorStrategy": "any",
   "materialTendency": "any"
  },
  "slots": [
   {
    "slot": "bottom",
    "type": "宽直筒裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "厚底鞋",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "裤子很宽，鞋子不能太小（会头重脚轻）；裤子很窄，鞋子不能太大（会笨重突兀）。裤脚与鞋面自然接触最利落。"
 },
 {
  "id": "anchor_m10",
  "anchorHash": "18ef4b6b28a4",
  "gender": "male",
  "category": "袜子过渡法则",
  "scene": [
   "通用"
  ],
  "bodyType": [
   "通用"
  ],
  "designParams": {
   "formality": "any",
   "density": "any",
   "colorStrategy": "any",
   "materialTendency": "any"
  },
  "slots": [
   {
    "slot": "bottom",
    "type": "长裤",
    "color": "",
    "fit": ""
   },
   {
    "slot": "shoes",
    "type": "运动鞋",
    "color": "",
    "fit": ""
   },
   {
    "slot": "accessory",
    "type": "袜子",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "袜子是腿部视觉的过渡层。千万不要穿高反差颜色（如黑裤+白袜），会在脚踝截断腿线。深裤配深袜，白鞋配白袜。"
 },
 {
  "id": "anchor_m11",
  "anchorHash": "c1381cd5e894",
  "gender": "male",
  "category": "衬衫合身底线",
  "scene": [
   "通用"
  ],
  "bodyType": [
   "通用"
  ],
  "designParams": {
   "formality": "linear",
   "density": "minimal",
   "colorStrategy": "any",
   "materialTendency": "structured"
  },
  "slots": [
   {
    "slot": "top",
    "type": "衬衫",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "买衬衫先看五处：领子解扣能立住；肩线在肩峰；面料不薄透；颜色纯净；袖子不盖手掌。先修细节，再买新衣。"
 },
 {
  "id": "anchor_f08",
  "anchorHash": "0eb7bc3dd400",
  "gender": "female",
  "category": "肩袖修饰",
  "scene": [
   "通用"
  ],
  "bodyType": [
   "肩宽",
   "背厚"
  ],
  "designParams": {
   "formality": "any",
   "density": "any",
   "colorStrategy": "any",
   "materialTendency": "structured"
  },
  "slots": [
   {
    "slot": "top",
    "type": "正肩T恤",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "不是肩宽是衣服画宽的。拒绝过度落肩、硬挺横向飞袖和肩头高泡泡袖。选自然正肩、袖口留量、平缓泡泡袖，肩线会顺很多。"
 },
 {
  "id": "anchor_f09",
  "anchorHash": "a5c5368db6c6",
  "gender": "female",
  "category": "叠穿留白",
  "scene": [
   "秋冬",
   "通勤"
  ],
  "bodyType": [
   "圆身",
   "微胖"
  ],
  "designParams": {
   "formality": "linear",
   "density": "moderate",
   "colorStrategy": "contrast",
   "materialTendency": "structured"
  },
  "slots": [
   {
    "slot": "top",
    "type": "挺括外套",
    "color": "",
    "fit": ""
   },
   {
    "slot": "top",
    "type": "衬衫",
    "color": "",
    "fit": ""
   },
   {
    "slot": "bottom",
    "type": "直筒裤",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "领口露一点（黄金三角区），外套敞开穿制造两条竖线。内薄外挺，绝不臃肿。"
 },
 {
  "id": "anchor_f10",
  "anchorHash": "907e4165dc77",
  "gender": "female",
  "category": "裙装避坑",
  "scene": [
   "通用"
  ],
  "bodyType": [
   "小个子",
   "梨形"
  ],
  "designParams": {
   "formality": "any",
   "density": "any",
   "colorStrategy": "any",
   "materialTendency": "any"
  },
  "slots": [
   {
    "slot": "bottom",
    "type": "半身裙",
    "color": "",
    "fit": ""
   }
  ],
  "tips": "小个子别穿超长拖地裙和刚好卡在小腿肚的裙长；梨形别穿包臀紧身裙；腿粗避开紧身短裙，选A字或开叉款。"
 }
]
"""#
}

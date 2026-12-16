# Sofu Phase 5 代码核查

基线为 refactor/styling-core-phase5 的 62d5843。本表根据源码判断覆盖范围，旧界面未做设备验收。下文路径相对 ios-sofu/Sofu，核心文件在 Engine/StylingCore。对照测试位于 ios-sofu/SofuTests/RecommendationComparisonTests.swift。

## 新引擎

| 项目 | 状态 | 依据与边界 |
| --- | --- | --- |
| 生成、评估、排序 | 已实现 | StylingCoreProtocols.swift 定义可替换接口，StylingEngine.recommend 依次生成、逐套评价、汇总加权分、选出候选。默认实现使用规则，无收费服务调用。 |
| 硬约束与审美 | 已实现基础 | StylingHardConstraintChecker.inspect 检查归属、可用性、锁定和当天整套排除。StylingRuleEvaluator 分开评价颜色、材质、比例、场景等，StylingCandidateRanker 过滤不合格结果。 |
| 解释与确定性 | 部分 | 结果含 findings、dimensionScores、revisionSuggestions、diagnostics。生成按 requestID 和单品 ID 排序，排序同分按候选 ID 决定。LegacyStylingInputAdapter.request 沿用随机 UUID 默认值，同一天重复创建请求仍可能不同。固定输入对照不能据此承诺逐次同序。 |
| 多样性 | 基线部分，本次增强 | 原生成器交替遍历连衣裙和上下装，每个基础组合可先占 12 个名额。现在每个可行基础先取一套，再补充变体，轮换鞋、外套、包及配饰，保留单基础 12 个和全局上限。排序按完整单品集合去重；鞋、包、配饰和锁定件不计重叠惩罚。预算仍会截断搜索，不能保证每种搭配都出现。 |
| 风格标签 | 部分 | StylingCandidateGenerator.styleDirections 优先采用偏好和允许的原则，单件标签仅作补充，不按单件风格硬筛。仍有方向数上限；无可用方向且默认风格被明确排斥时会返回空。 |
| 锚点与技巧 | 部分，技巧尚未接入 | LegacyStylingInputAdapter.principles 转换类别、设计参数和贴士，未复制槽位配方。生成器按 family 关联 principleIDs，评价器未利用详细原则。旧 Engine/FivePipeline.swift 调用 Engine/StyleTip.swift 的 StyleTipLibrary.pick，读取 Resources/style_tips.json，依赖 ItemAttrs.text、neckline、SixContext.shape 等。validation 的替身缺少这些字段和真实匹配器。后续宜在影子结果上附可选建议，保留命中原因和技巧 ID，验证场景、身形与无匹配情况，不改变资格或分数。 |
| Oversize | 部分 | LegacyItemAdapter 区分明确偏大和一般宽松。生成器给出附带舒适性和偏好条件的转换建议，未验证实际穿着效果。 |
| 鞋与配饰 | 部分 | 有可用鞋时生成器带鞋，无鞋仍可出候选；包和配饰可选。旧 AccessoryMount、StyleTipLibrary 的完整搭配建议没有迁入。 |
| 短期拒绝 | 新核心已区分，旧链路待核对 | LegacyStylingInputAdapter.request 将当日整套排除、临时单件回避、近期整套分别映射。近期只影响排序，新核心不写长期偏好、不追问。旧 Store/SofuStore+V11.swift 中单件跨日累计跳过三次可标记 userDisliked，Engine/FivePipeline.swift 在空结果时可清空整套排除重试。不能将新核心保证外推到旧入口。 |
| 天气、湿度、通勤 | 部分 | Engine/WeatherService.swift 提供旧天气能力。新适配器映射体感、雨和湿度；StylingRuleEvaluator.lifestyleFit 使用体感和雨，未见湿度参与评分。通勤方式仍传 unknown，骑行规则需调用者提供方式。 |
| 身体画像 | 部分 | Views/Profile/BodyMeasureSection.swift、BodyTraitsSection.swift 保留旧采集。新 bodyProfile 只转入自述关注点，未从不完整数据推断体型。 |

## 原有产品与后续范围

| 项目 | 状态与证据 |
| --- | --- |
| 推荐入口 | 旧 Store/SofuStore.curateIfNeeded 与 SofuStore+V10.generateDress 继续服务界面。LegacyStylingShadowRunner 仅供影子调用，不替换用户推荐。 |
| 衣橱、批量识别、辅助线 | 已有 Views/Wardrobe/WardrobeView、BatchAddView.process、AddItemSheet 和 Views/Journal/CameraView 品类引导。新引擎只读取已有单品投影。 |
| 分级服务 | 未找到完整用户服务等级与权益控制链路。GapPlanSection 的购物预算档位不能证明服务分级已实现。后续需先明确分级含义。 |
| 图集与日历 | Views/Journal/JournalView 可选当日套装，Views/Today/TodayView 的“今天穿了”直接调用 Store/SofuStore.toggleWear，无需先上传照片。未接影子候选。 |
| 想买与尺码 | Views/Wardrobe/PasteProductSheet、WardrobeSheets、Engine/SizeAdvisor 已有旧路径，未接新核心。 |
| 妆发 | Engine/V8Advisors 和 Views/Today/TodayView 保留旧建议与展示，未联调服务。 |
| 里程碑和年末总结 | Views/Profile/JourneyView 有里程碑与年度回顾页面，未接影子引擎。 |

## 本次验证

- validation/Tests/StylingCoreTests/SearchBudgetTests.swift 固定 requestID 和衣橱。修改前两项测试共四处失败，六个名额仅出现两个不同整套。修改后六个不同整套覆盖三双鞋、两件外套、两个包，倒序衣橱结果一致。另一用例在三个名额下同时覆盖连衣裙、两件不同上衣，复用锁定鞋并避开已拒绝整套。
- Swift 6.1 Linux 独立包 30 项通过，Release 构建通过。该包使用 LegacyValidationStubs，真实 App 的 FivePipeline 与 ShadowRunner 对照仍待 Xcode 运行。
- 核心保留 Swift 纯逻辑和协议边界。本轮没有 Android、收费 AI、服务分级或生产入口改动。

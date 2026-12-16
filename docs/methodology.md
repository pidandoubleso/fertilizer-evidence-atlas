# 方法与复现说明

## 1. 研究问题

项目研究的问题不是“某款肥料是否有效”，而是：如何把五个企业技术表述转换为透明、可检索、可复现的学术文献代理概念，并量化展示相邻研究的文献规模、传播、开放程度、主题和主要来源。

这使项目既能服务硕士课题的文献综述，也能作为 AI4S 作业中的真实数据分析任务。

## 2. 数据来源与样本框

- 数据源：OpenAlex Works API。
- 检索字段：`title_and_abstract.search`。
- 时间：2010-01-01 至 2026-12-31。
- 文献类型：`article` 与 `review`。
- 抽样方式：每个检索式按 OpenAlex 默认相关性排序取前 30 条。
- 检索式数量：5 个技术透镜 × 4 个检索式 = 20 个。

该样本是面向研究发现的 Top-N 文献景观样本，不是 PRISMA 系统综述，也不代表 OpenAlex 全库的文献比例。

## 3. 五类技术代理

| 企业技术名称 | 学术代理概念 | 主要检索词示例 | 解释边界 |
|---|---|---|---|
| 多维养分融合技术 | 多养分平衡与综合养分管理 | balanced fertilization; multi-nutrient fertilizer; NPK micronutrient synergy | 不把企业配方视为已公开或被论文验证 |
| 多氮合一协同技术 | 混合氮源、铵硝比例与增强效率氮肥 | mixed nitrogen sources; ammonium nitrate ratio; urea ammonium nitrate | “多氮”不被预先假定为某种具体盐或包膜组合 |
| 中微元素协同技术 | 中量/微量元素供给、互作与生物强化 | micronutrient fertilization; secondary micronutrient; boron zinc interaction | 协同、拮抗和单一元素效应均属于相关证据 |
| 双重螯合增效技术 | 螯合配体、稳定性和微量元素利用 | chelated micronutrient; EDDHA iron chelate; amino acid chelated fertilizer | “双重螯合”无统一学术定义，不能推断企业配方含两种配体 |
| 速效长效增效技术 | 速效与缓/控释、水溶与释放调控 | controlled release kinetics; polymer coated urea; water soluble controlled release | 缓释、控释、抑制剂和水溶组合作为相邻证据 |

完整定义、边界、查询文本和核心/机制角色见 `config/technology-taxonomy.json`。

## 4. 规范化与分类

1. 以 OpenAlex ID 作为唯一键，同时保存规范化 DOI。
2. 原始命中中标记为撤稿的记录不进入最终语料。
3. 同一文献若被多个检索式命中，保留全部技术标签与来源查询。
4. 每个“技术透镜 × 查询”保留 OpenAlex `relevance_score`。
5. 文献的主透镜是其在各匹配透镜中最高相关性分数对应的透镜；同分时按配置顺序决定。
6. 只要至少命中一个 `core` 查询，`evidenceFit` 为 `core`；否则为 `mechanism`。这是代理接近度，不是论文质量评级。

## 5. 指标

- **交叉命中数**：允许一篇文献同时计入多个技术透镜。
- **主透镜文献数**：每篇文献只计一次，适合无重叠的年度构成统计。
- **引文速度**：`cited_by_count / max(1, snapshotYear - publication_year + 1)`，单位为被引次数/年。
- **开放获取占比**：OpenAlex `open_access.is_oa = true` 的记录数除以相应分母。
- **期刊集中度**：按 OpenAlex 来源显示名对唯一文献计数。
- **主题矩阵**：统计每篇文献所带的前五个 OpenAlex Topics 与主透镜的交叉频数。

引文速度只减轻而不能消除论文年龄优势，也不能反映研究设计、样本量、田间代表性或负面结果。

## 6. 质量门槛

流水线只有在以下项目全部通过后才返回成功：

1. 最终语料非空；
2. OpenAlex ID 无重复；
3. 非空 DOI 无重复且格式合法；
4. 题名与年份存在；
5. 发表年份位于配置窗口；
6. 最终语料不含撤稿记录；
7. 每个启用查询均抓到结果；
8. 处理后文件哈希可核验；
9. 网页数据包含处理后语料的每个 ID。

详细规则见 `.agent/skills/fertilizer-evidence-atlas/references/scoring-and-qc.md`。

# 数据字典

## `data/raw/openalex-corpus.json`

原始选择字段快照，保留每个检索式返回的重复命中，用于审计与离线重建。

| 字段 | 含义 |
|---|---|
| `meta` | 数据源、快照日期、抓取时间、时间窗、类型和每式条数 |
| `queries[]` | 查询 ID、技术 ID、角色、文本、理由、API URL、报告总命中与抓取数 |
| `responses[].results[]` | OpenAlex 对每个查询返回的所选字段原始对象 |

## `data/processed/works.json`

按 OpenAlex ID 去重、排除撤稿后的规范化文献。

| 字段 | 含义 |
|---|---|
| `openalexId` | OpenAlex Work ID，例如 `W...` |
| `doi` | 规范化小写 DOI，不含解析域名 |
| `title`, `publicationYear`, `publicationDate` | 基本书目信息 |
| `authors[]`, `authorLine` | 完整作者数组与页面用作者行 |
| `journal` | OpenAlex 主来源显示名 |
| `type` | `article` 或 `review` |
| `language` | OpenAlex 语言代码或 `unknown` |
| `citedByCount` | 快照时 OpenAlex 被引次数 |
| `citationVelocity` | 被引次数除以发表至快照年的年数 |
| `isOpenAccess`, `oaStatus`, `oaUrl` | OpenAlex 开放获取字段 |
| `topics[]` | 每条记录前五个 OpenAlex Topics |
| `categories[]` | 所有命中的技术透镜 ID |
| `primaryCategory` | 最高相关性命中的技术透镜 |
| `evidenceFit` | `core` 或 `mechanism` 的代理接近度 |
| `matchedQueries[]` | 每个命中的查询 ID、技术 ID、角色与相关性 |

## `data/processed/analysis.json`

| 字段 | 含义 |
|---|---|
| `corpus` | 总量、去重数、撤稿排除数、OA、引文、年份等总览 |
| `categories[]` | 每个技术透镜的定义、交叉/主透镜计数、OA 与引文速度 |
| `publicationTrend[]` | 年 × 主透镜的唯一文献计数 |
| `topVenues[]` | 按唯一文献数排序的来源 |
| `languages[]` | 语言分布 |
| `topicMatrix[]` | 高频 OpenAlex 主题 × 主透镜频数 |
| `queryStats[]` | 每个检索式的全库总命中、抓取、唯一入样 |
| `topWorksByVelocity[]` | 引文速度最高的记录，仅供浏览，不作质量排名 |

## `data/processed/quality-report.json`

记录每个质量门槛的通过状态、问题清单与 SHA-256 哈希。状态只有 `passed` 才允许正常结束。

## `data/exports/`

- `literature-library.csv`：便于 Excel、R 或 Python 处理。
- `literature-library.bib`：便于 Zotero、EndNote、LaTeX 导入。
- `literature-library.ris`：便于文献管理软件与中文文献工作流导入。

CSV/BibTeX/RIS 的摘要字段为空，因为本工作流未请求 OpenAlex 的倒排索引摘要字段；页面以题名、作者、来源、OpenAlex 主题和原始记录链接作为最小可核验记录。

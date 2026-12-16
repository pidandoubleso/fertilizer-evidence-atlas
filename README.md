# 迪斯科肥料五大增效技术：文献证据图谱

这是一个面向硕士科研需求的 AI4S 数据分析与可视化项目。项目把“多维养分融合、多氮合一协同、中微元素协同、双重螯合增效、速效长效增效”五个行业技术名称转换为可检索的学术代理概念，基于 OpenAlex 的真实文献元数据建立可追溯文献库、定量指标、交互式证据图谱和可复现工作流。

> 研究边界：五个中文名称属于行业/企业技术表述，本项目只分析相邻学术文献的格局，不把检索结果或引文指标解释为任何迪斯科具体产品的功效证明。

## 项目亮点

- **本次快照结果**：502 篇唯一文献、20 个检索式、298 个来源、59.2% 开放获取；全部强制质检通过。
- **自建可复用 SKILL**：位于 `.agent/skills/fertilizer-evidence-atlas/SKILL.md`，明确输入、分类、统计、绘图、质检和输出规则。
- **真实科研数据**：20 个英文检索式从 OpenAlex Works API 拉取，保留原始快照与检索登记表。
- **透明分类**：单篇文献可以同时命中多个技术透镜；主透镜由最高 OpenAlex 相关性分数决定。
- **定量分析**：文献量、年度构成、开放获取率、引文速度、主要期刊和主题矩阵。
- **交互式文献库**：可按关键词、技术透镜、证据接近度、OA 与多种顺序筛选，并支持 CSV、BibTeX、RIS 导出。
- **质量门槛**：自动检查重复 ID/DOI、题名、年份窗口、DOI 格式、空检索、撤稿与数据哈希。
- **GitHub Pages 就绪**：`site/` 是完整静态站点，`.github/workflows/pages.yml` 可在推送后部署。

## 快速查看

先运行下面的离线重建命令，再直接用浏览器打开 `site/index.html`。页面不需要服务器或前端构建工具；重建脚本会从冻结快照生成 `site/data/library.js` 和三种下载文件。

## 目录

```text
.agent/skills/fertilizer-evidence-atlas/  自建 SKILL、参考规则与主工作流脚本
config/technology-taxonomy.json          五类技术定义、边界和 20 个检索式
data/raw/openalex-corpus.json            原始 API 选择字段快照（含重复命中）
data/processed/                          规范化文献、统计、质检与调用记录
data/exports/                            CSV、BibTeX、RIS 文献库
site/                                    GitHub Pages 静态网站
docs/                                    分析报告与复现说明
.github/workflows/pages.yml              GitHub Pages 自动部署
```

## 重新运行

当前工作流在 Windows PowerShell 5.1 上开发和验证，联网刷新使用系统已安装的 Microsoft Edge 无头模式访问 OpenAlex。

```powershell
# 首次或需要刷新 OpenAlex 快照
powershell -ExecutionPolicy Bypass -File .\scripts\run-pipeline.ps1 -Refresh

# 使用仓库内快照离线重建
powershell -ExecutionPolicy Bypass -File .\scripts\run-pipeline.ps1
```

脚本会把自建 SKILL 名称、时间、模式、检索式和输出写入 `data/processed/invocation.json`，并运行 `data/processed/quality-report.json` 中的强制质检。

## 发布到 GitHub Pages

在具备 Git 与 GitHub 登录凭据的环境中：

```bash
git init
git add .
git commit -m "Build fertilizer evidence atlas AI4S project"
git branch -M main
git remote add origin https://github.com/<你的用户名>/<仓库名>.git
git push -u origin main
```

随后在 GitHub 仓库的 **Settings → Pages → Build and deployment** 中选择 **GitHub Actions**。推送到 `main` 或手动运行 `Deploy GitHub Pages` 工作流后，页面会发布在 `https://<你的用户名>.github.io/<仓库名>/`。

## 引用与许可

- OpenAlex 文献元数据按 OpenAlex 条款使用，页面保留逐条 OpenAlex 原始记录链接。
- 本项目自己的代码、分析文本与图表采用 CC BY 4.0，详见 `LICENSE`。

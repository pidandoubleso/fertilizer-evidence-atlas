# 工作流调用记录

## 调用对象

- 自建 SKILL：`fertilizer-evidence-atlas`
- 定义文件：`.agent/skills/fertilizer-evidence-atlas/SKILL.md`
- 执行脚本：`.agent/skills/fertilizer-evidence-atlas/scripts/run-pipeline.ps1`
- 根目录入口：`scripts/run-pipeline.ps1`

## 调用方式

联网刷新：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-pipeline.ps1 -Refresh
```

从冻结快照离线重建：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-pipeline.ps1
```

## 运行留痕

脚本每次成功调用都会把以下字段写入 `data/processed/invocation.json`：

- `skillName`、`skillPath`
- `invokedAt`、`mode`
- `inputSource`、`perPage`
- `queryCount` 与 `queryTexts`
- 输出文件路径

数据获取统计、分类状态与哈希写入：

- `data/processed/analysis.json`
- `data/processed/quality-report.json`

GitHub Actions 在部署前使用同一根目录入口从仓库内 OpenAlex 快照重建数据，因此网页、引文导出与质量报告不是仅在本机手工生成的一次性文件。

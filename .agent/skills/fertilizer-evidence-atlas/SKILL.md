---
name: fertilizer-evidence-atlas
description: Build a validated OpenAlex literature library and interactive evidence atlas for the five Disco fertilizer technologies. Use when updating the molecular/nutrient-synergy literature corpus, regenerating bibliometric charts and exports, or auditing the reproducibility of this AI4S project.
metadata:
  short-description: Reproducible fertilizer literature landscape workflow
---

# Fertilizer Evidence Atlas

## Outcome

Turn a declared set of OpenAlex searches into a traceable literature library for five fertilizer technology lenses: multi-nutrient integration, multi-nitrogen synergy, secondary/micronutrient synergy, chelation, and fast-plus-slow nutrient supply. Produce normalized records, citation exports, quantitative summaries, quality checks, and data files for the GitHub Pages dashboard.

The five Chinese technology names are proprietary/industry labels. Treat them as **search lenses**, not as validated chemical mechanisms or evidence that a branded product has the claimed effect. Every generated report must retain this distinction.

## Inputs

- `config/technology-taxonomy.json`: canonical technology IDs, definitions, boundaries, and the exact OpenAlex query strings.
- OpenAlex Works API responses requested with `title_and_abstract.search`, publication dates `2010-01-01` through `2026-12-31`, and types `article|review`.
- A current Windows environment with Microsoft Edge for acquisition, or the committed `data/raw/openalex-corpus.json` snapshot for offline rebuilding.

Do not silently change a query, date window, per-query limit, or technology definition. Record such a change in the config and regenerated invocation log.

## Workflow

1. **Invoke and record scope.** Read this file and the taxonomy before running analysis. Capture the skill name, timestamp, input source, per-query limit, and query strings in `data/processed/invocation.json`.
2. **Acquire.** Run `scripts/run-pipeline.ps1` from the repository root. With `-Refresh`, request each query from OpenAlex, log the reported total and retrieved count, and save a combined raw snapshot. Without `-Refresh`, use the committed snapshot. Never substitute invented records when acquisition fails.
3. **Normalize and deduplicate.** Prefer the OpenAlex work ID as the key and normalized DOI as a secondary identifier. Reconstruct abstracts from OpenAlex's inverted index. Preserve all matched query IDs, relevance scores, and technology tags on cross-cutting works.
4. **Classify transparently.** A work receives every technology lens whose query retrieved it. Its primary lens is the matched lens with the highest OpenAlex relevance score; break ties by taxonomy order. A work matched by a `core` query is labelled `core`; otherwise label it `mechanism`.
5. **Quantify.** Compute corpus totals, annual counts, technology counts, open-access rates, citation velocity (`cited_by_count / max(1, snapshotYear - publication_year + 1)`), venue counts, topic-by-technology counts, and query provenance. Report distributions and denominators; do not rank technologies by raw citation totals.
6. **Build outputs.** Generate the processed JSON, CSV, BibTeX, RIS, quality report, and `site/data/library.js`. The static dashboard reads only the generated data file and requires no runtime API.
7. **Validate before delivery.** Fail the run when any required quality gate fails: duplicate OpenAlex IDs, missing titles/years, out-of-window records, retracted records in the final corpus, malformed DOIs, empty results for an enabled query, missing generated site data, or a SHA-256 mismatch between the processed corpus and manifest.
8. **Publish.** Commit the repository and let `.github/workflows/pages.yml` deploy `site/`. If credentials or Git tooling are unavailable, deliver the repository package and explicitly state that the public URL was not created.

## Metric rules

- Use `primaryCategory` for non-overlapping charts; use all `categories` for technology-level discovery counts.
- Citation velocity reduces, but does not remove, the age advantage of older papers. Label it as a descriptive indicator.
- Open-access share is based on OpenAlex `open_access.is_oa`, not on whether a PDF is downloadable.
- Venue counts use the normalized source display name; do not merge names manually without recording the crosswalk.
- A small result count means the proxy query found limited direct literature, not that the industrial technology is ineffective.

## Quality and reporting

The output must include the exact search date, source, inclusion rules, query table, duplicate count, retracted count, language mix, and limitations. Separate observed bibliometric facts from interpretation. Keep raw/processed data, code, config, and generated outputs in the repository so another person can rerun the workflow.

## Outputs

- `data/raw/openalex-corpus.json`
- `data/processed/works.json`
- `data/processed/analysis.json`
- `data/processed/quality-report.json`
- `data/processed/invocation.json`
- `data/exports/literature-library.csv`
- `data/exports/literature-library.bib`
- `data/exports/literature-library.ris`
- `site/data/library.js`
- `site/downloads/*`

The executable implementation is in `scripts/run-pipeline.ps1`. Read `references/scoring-and-qc.md` only when changing classification, indicators, or quality gates.

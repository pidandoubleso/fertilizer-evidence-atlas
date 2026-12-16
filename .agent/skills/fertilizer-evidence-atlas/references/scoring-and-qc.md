# Scoring and quality control

## Classification

Each OpenAlex work can enter the corpus through more than one query. `categories` lists every matched technology lens. `primaryCategory` is the lens of the matched query with the highest OpenAlex `relevance_score`; taxonomy order is the deterministic tie-breaker.

`evidenceFit` is `core` when at least one matched query has role `core`, otherwise `mechanism`. This describes the search-proxy proximity only. It is not a GRADE-style quality rating and must not be presented as one.

## Indicators

- `citationVelocity = cited_by_count / max(1, snapshotYear - publication_year + 1)`.
- `isOpenAccess = open_access.is_oa`.
- `language` is the OpenAlex language code, with missing values counted as `unknown`.
- A record is `review` only when `type` is `review`; all other retained records are `article`.

## Mandatory gates

1. At least one work is present.
2. OpenAlex IDs and normalized DOIs are unique among non-empty values.
3. Titles and publication years are present.
4. Every publication year is between the configured lower and upper year.
5. No retracted work enters the final corpus.
6. Every enabled query returns at least one work.
7. The processed corpus manifest hash equals the SHA-256 of canonical work data.
8. The dashboard data file exists and contains every work in the processed corpus.

## Interpretation guardrails

The corpus is a relevance-ranked landscape sample, not an exhaustive systematic review. Top-N retrieval per query makes counts sensitive to the configured `perPage`. Do not infer product performance, causal superiority, or prevalence in the full literature from this sample.

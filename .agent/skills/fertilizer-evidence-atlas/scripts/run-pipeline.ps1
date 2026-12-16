param(
    [string]$ProjectRoot = "",
    [switch]$Refresh,
    [int]$PerPage = 0
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..\..")).Path
} else {
    $ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path
}

$TaxonomyPath = Join-Path $ProjectRoot "config\technology-taxonomy.json"
$RawPath = Join-Path $ProjectRoot "data\raw\openalex-corpus.json"
$ProcessedDir = Join-Path $ProjectRoot "data\processed"
$ExportDir = Join-Path $ProjectRoot "data\exports"
$SiteDataDir = Join-Path $ProjectRoot "site\data"
$SiteDownloadDir = Join-Path $ProjectRoot "site\downloads"
$InvocationPath = Join-Path $ProcessedDir "invocation.json"
$WorksPath = Join-Path $ProcessedDir "works.json"
$AnalysisPath = Join-Path $ProcessedDir "analysis.json"
$QualityPath = Join-Path $ProcessedDir "quality-report.json"

foreach ($dir in @($ProcessedDir, $ExportDir, $SiteDataDir, $SiteDownloadDir, (Split-Path $RawPath -Parent))) {
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
}

function Write-Utf8NoBom {
    param([string]$Path, [string]$Text)
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $encoding)
}

function Write-JsonFile {
    param([string]$Path, $Object, [int]$Depth = 30, [switch]$Compress)
    if ($Compress) {
        $json = $Object | ConvertTo-Json -Depth $Depth -Compress
    } else {
        $json = $Object | ConvertTo-Json -Depth $Depth
    }
    Write-Utf8NoBom -Path $Path -Text $json
}

function Get-TextSha256 {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        $hash = $sha.ComputeHash($bytes)
        return (($hash | ForEach-Object { $_.ToString("x2") }) -join "")
    } finally {
        $sha.Dispose()
    }
}

function Get-FileSha256 {
    param([string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($Path)
        try {
            $hash = $sha.ComputeHash($stream)
            return (($hash | ForEach-Object { $_.ToString("x2") }) -join "")
        } finally {
            $stream.Dispose()
        }
    } finally {
        $sha.Dispose()
    }
}

function Normalize-Doi {
    param([string]$Doi)
    if ([string]::IsNullOrWhiteSpace($Doi)) { return "" }
    $value = $Doi.Trim()
    $value = $value -replace "^https?://(dx\.)?doi\.org/", ""
    return $value.TrimEnd(".").ToLowerInvariant()
}

function Get-OpenAlexKey {
    param([string]$Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return "" }
    return ($Url -split "/")[-1]
}

function Convert-InvertedAbstract {
    param($Index)
    if ($null -eq $Index) { return "" }
    $pairs = New-Object System.Collections.ArrayList
    foreach ($property in $Index.PSObject.Properties) {
        foreach ($position in @($property.Value)) {
            [void]$pairs.Add([pscustomobject]@{
                Position = [int]$position
                Token = [string]$property.Name
            })
        }
    }
    if ($pairs.Count -eq 0) { return "" }
    return (($pairs | Sort-Object Position | ForEach-Object { $_.Token }) -join " ")
}

function Invoke-OpenAlexWithEdge {
    param(
        [string]$Url,
        [string]$EdgePath,
        [string]$ProjectRootPath
    )

    $tempRoot = [System.IO.Path]::GetTempPath()
    $profile = Join-Path $tempRoot ("fertilizer-evidence-atlas-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $profile | Out-Null
    try {
        $arguments = @(
            "--headless=new",
            "--no-sandbox",
            "--disable-gpu",
            "--disable-software-rasterizer",
            "--disable-dev-shm-usage",
            "--no-first-run",
            "--user-data-dir=$profile",
            "--dump-dom",
            $Url
        )
        $previousErrorPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $dom = & $EdgePath @arguments 2>$null | Out-String
        } finally {
            $ErrorActionPreference = $previousErrorPreference
        }
        if ([string]::IsNullOrWhiteSpace($dom)) {
            throw "Edge returned an empty DOM for $Url"
        }
        $match = [regex]::Match($dom, "<pre>(.*?)</pre>", [System.Text.RegularExpressions.RegexOptions]::Singleline)
        if (-not $match.Success) {
            $preview = $dom.Substring(0, [Math]::Min(400, $dom.Length))
            throw "OpenAlex JSON wrapper was not found. Response preview: $preview"
        }
        $jsonText = [System.Net.WebUtility]::HtmlDecode($match.Groups[1].Value)
        $payload = $jsonText | ConvertFrom-Json
        if ($null -ne $payload.error) {
            throw "OpenAlex API error for $Url"
        }
        return $payload
    } finally {
        try {
            $resolvedProfile = (Resolve-Path -LiteralPath $profile -ErrorAction SilentlyContinue).Path
            $resolvedTemp = [System.IO.Path]::GetFullPath($tempRoot)
            if ($resolvedProfile -and $resolvedProfile.StartsWith($resolvedTemp, [System.StringComparison]::OrdinalIgnoreCase)) {
                Remove-Item -LiteralPath $resolvedProfile -Recurse -Force -ErrorAction SilentlyContinue
            }
        } catch {
            # Cache cleanup must not mask a successful API response.
        }
    }
}

$taxonomy = Get-Content -Raw -Encoding UTF8 -LiteralPath $TaxonomyPath | ConvertFrom-Json
$snapshotDate = [datetime]::ParseExact($taxonomy.project.snapshotDate, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
$snapshotYear = $snapshotDate.Year
$effectivePerPage = $taxonomy.filters.perPage
if ($PerPage -gt 0) { $effectivePerPage = $PerPage }

$categoryOrder = @{}
$queryOrder = @{}
$allQueries = New-Object System.Collections.ArrayList
for ($ci = 0; $ci -lt $taxonomy.categories.Count; $ci++) {
    $category = $taxonomy.categories[$ci]
    $categoryOrder[$category.id] = $ci
    for ($qi = 0; $qi -lt $category.queries.Count; $qi++) {
        $query = $category.queries[$qi]
        $queryKey = "$($category.id)|$($query.id)"
        $queryOrder[$queryKey] = $qi
        [void]$allQueries.Add([pscustomobject]@{
            categoryId = $category.id
            categoryName = $category.name
            queryId = $query.id
            text = $query.text
            role = $query.role
            rationale = $query.rationale
        })
    }
}

if ($Refresh) {
    $edgeCandidates = @(
        "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        "C:\Program Files\Microsoft\Edge\Application\msedge.exe"
    )
    $edgePath = $edgeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $edgePath) {
        throw "Microsoft Edge was not found. Re-run without -Refresh to rebuild from the committed snapshot."
    }

    $responses = New-Object System.Collections.ArrayList
    $queryMetadata = New-Object System.Collections.ArrayList
    $types = ($taxonomy.filters.types -join "|")
    $typesEncoded = [uri]::EscapeDataString($types)
    $selectFields = @(
        "id", "doi", "title", "publication_year", "publication_date", "authorships",
        "primary_location", "open_access", "cited_by_count", "type", "language",
        "is_retracted", "topics", "relevance_score", "biblio"
    ) -join ","

    foreach ($query in $allQueries) {
        $encodedQuery = [uri]::EscapeDataString($query.text)
        $filterValue = "title_and_abstract.search:$encodedQuery,from_publication_date:$($taxonomy.filters.fromDate),to_publication_date:$($taxonomy.filters.toDate),type:$typesEncoded"
        $url = "https://api.openalex.org/works?filter=$filterValue&per-page=$effectivePerPage&select=$selectFields"
        Write-Host ("Fetching {0}: {1}" -f $query.queryId, $query.text)
        $payload = Invoke-OpenAlexWithEdge -Url $url -EdgePath $edgePath -ProjectRootPath $ProjectRoot
        $retrieved = 0
        if ($null -ne $payload.results) { $retrieved = @($payload.results).Count }
        [void]$responses.Add([pscustomobject]@{
            queryId = $query.queryId
            categoryId = $query.categoryId
            role = $query.role
            text = $query.text
            total = [int]$payload.meta.count
            retrieved = $retrieved
            results = @($payload.results)
        })
        [void]$queryMetadata.Add([pscustomobject]@{
            queryId = $query.queryId
            categoryId = $query.categoryId
            categoryName = $query.categoryName
            role = $query.role
            text = $query.text
            rationale = $query.rationale
            apiUrl = $url
            reportedTotal = [int]$payload.meta.count
            retrieved = $retrieved
        })
    }

    $rawSnapshot = [ordered]@{
        meta = [ordered]@{
            source = "OpenAlex Works API"
            snapshotDate = $taxonomy.project.snapshotDate
            retrievedAt = [datetime]::UtcNow.ToString("o")
            perPage = $effectivePerPage
            fromDate = $taxonomy.filters.fromDate
            toDate = $taxonomy.filters.toDate
            types = @($taxonomy.filters.types)
            acquisitionMethod = "Microsoft Edge headless fetch of OpenAlex JSON"
        }
        queries = @($queryMetadata)
        responses = @($responses)
    }
    Write-JsonFile -Path $RawPath -Object $rawSnapshot -Depth 30
} else {
    if (-not (Test-Path -LiteralPath $RawPath)) {
        throw "No raw snapshot exists at $RawPath. Run once with -Refresh."
    }
    $rawSnapshot = Get-Content -Raw -Encoding UTF8 -LiteralPath $RawPath | ConvertFrom-Json
    Write-Host "Using committed OpenAlex snapshot: $RawPath"
}

$rawMeta = $rawSnapshot.meta
$queryMetadata = @($rawSnapshot.queries)
$responses = @($rawSnapshot.responses)
$rawRecordCount = 0
$retractedExcluded = 0
$workMap = [ordered]@{}
$doiMap = @{}
$queryUniqueHits = @{}

foreach ($response in $responses) {
    $queryUniqueHits[$response.queryId] = New-Object System.Collections.Generic.HashSet[string]
    foreach ($result in @($response.results)) {
        $rawRecordCount++
        if ($result.is_retracted -eq $true) {
            $retractedExcluded++
            continue
        }
        $originalOpenAlexId = Get-OpenAlexKey -Url ([string]$result.id)
        if ([string]::IsNullOrWhiteSpace($originalOpenAlexId)) { continue }
        $doiCandidate = Normalize-Doi -Doi ([string]$result.doi)
        $openAlexId = $originalOpenAlexId
        if (-not [string]::IsNullOrWhiteSpace($doiCandidate) -and $doiMap.ContainsKey($doiCandidate)) {
            $openAlexId = [string]$doiMap[$doiCandidate]
        }
        [void]$queryUniqueHits[$response.queryId].Add($openAlexId)

        if (-not $workMap.Contains($openAlexId)) {
            $authors = @()
            if ($null -ne $result.authorships) {
                $authors = @($result.authorships | ForEach-Object { [string]$_.author.display_name } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
            $venue = "Unknown venue"
            $landingPage = ""
            if ($null -ne $result.primary_location) {
                if ($null -ne $result.primary_location.source -and -not [string]::IsNullOrWhiteSpace([string]$result.primary_location.source.display_name)) {
                    $venue = [string]$result.primary_location.source.display_name
                }
                $landingPage = [string]$result.primary_location.landing_page_url
            }
            $topicNames = @()
            if ($null -ne $result.topics) {
                $topicNames = @($result.topics | Select-Object -First 5 | ForEach-Object { [string]$_.display_name } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
            $doi = $doiCandidate
            $year = if ($null -ne $result.publication_year) { [int]$result.publication_year } else { 0 }
            $authorLine = ""
            if ($authors.Count -gt 0) {
                if ($authors.Count -le 6) {
                    $authorLine = $authors -join ", "
                } else {
                    $firstSix = @($authors | Select-Object -First 6)
                    $authorLine = [string]::Concat(($firstSix -join ", "), ", et al.")
                }
            }
            $workMap[$openAlexId] = @{
                _matches = New-Object System.Collections.ArrayList
                _primaryScores = @{}
                _categorySet = New-Object System.Collections.Generic.HashSet[string]
                openalexId = $openAlexId
                doi = $doi
                title = [string]$result.title
                publicationYear = $year
                publicationDate = [string]$result.publication_date
                authors = @($authors)
                authorLine = $authorLine
                journal = $venue
                type = [string]$result.type
                language = if ([string]::IsNullOrWhiteSpace([string]$result.language)) { "unknown" } else { [string]$result.language }
                citedByCount = if ($null -ne $result.cited_by_count) { [int]$result.cited_by_count } else { 0 }
                isOpenAccess = [bool]$result.open_access.is_oa
                oaStatus = if ($null -ne $result.open_access) { [string]$result.open_access.oa_status } else { "unknown" }
                oaUrl = if ($null -ne $result.open_access) { [string]$result.open_access.oa_url } else { "" }
                landingPageUrl = $landingPage
                abstract = Convert-InvertedAbstract -Index $result.abstract_inverted_index
                topics = @($topicNames)
                volume = if ($null -ne $result.biblio) { [string]$result.biblio.volume } else { "" }
                issue = if ($null -ne $result.biblio) { [string]$result.biblio.issue } else { "" }
                firstPage = if ($null -ne $result.biblio) { [string]$result.biblio.first_page } else { "" }
                lastPage = if ($null -ne $result.biblio) { [string]$result.biblio.last_page } else { "" }
                openAlexUrl = "https://openalex.org/$openAlexId"
            }
            if (-not [string]::IsNullOrWhiteSpace($doi)) {
                $doiMap[$doi] = $openAlexId
            }
        }

        $work = $workMap[$openAlexId]
        $matchKey = "$($response.queryId)|$($response.categoryId)"
        $existing = @($work._matches | Where-Object { $_.queryId -eq $response.queryId -and $_.categoryId -eq $response.categoryId } | Select-Object -First 1)
        if ($existing.Count -eq 0) {
            $relevance = if ($null -ne $result.relevance_score) { [double]$result.relevance_score } else { 0.0 }
            $categoryOrdinal = [int]$categoryOrder[[string]$response.categoryId]
            $queryKey = [string]$response.categoryId + "|" + [string]$response.queryId
            $queryOrdinal = [int]$queryOrder[$queryKey]
            $matchSortOrder = ($categoryOrdinal * 100) + $queryOrdinal
            [void]$work._matches.Add(@{
                queryId = [string]$response.queryId
                categoryId = [string]$response.categoryId
                role = [string]$response.role
                relevance = [Math]::Round($relevance, 4)
                sortOrder = $matchSortOrder
            })
            [void]$work._categorySet.Add([string]$response.categoryId)
            if (-not $work._primaryScores.ContainsKey([string]$response.categoryId) -or $relevance -gt $work._primaryScores[[string]$response.categoryId]) {
                $work._primaryScores[[string]$response.categoryId] = $relevance
            }
        }
    }
}

$works = New-Object System.Collections.ArrayList
$worksByPrimary = @{}
foreach ($category in $taxonomy.categories) {
    $worksByPrimary[$category.id] = 0
}

foreach ($id in $workMap.Keys) {
    $work = $workMap[$id]
    $categories = @($work._categorySet | Sort-Object { $categoryOrder[$_] })
    $primaryCategory = ""
    $bestScore = [double]::NegativeInfinity
    foreach ($categoryId in $categories) {
        $score = [double]$work._primaryScores[$categoryId]
        if ($score -gt $bestScore) {
            $bestScore = $score
            $primaryCategory = $categoryId
        }
    }
    $matches = @($work._matches | Sort-Object -Property sortOrder | ForEach-Object {
        [ordered]@{
            queryId = $_.queryId
            categoryId = $_.categoryId
            role = $_.role
            relevance = $_.relevance
        }
    })
    $evidenceFit = if (@($matches | Where-Object { $_.role -eq "core" }).Count -gt 0) { "core" } else { "mechanism" }
    $age = [Math]::Max(1, $snapshotYear - [int]$work.publicationYear + 1)
    $citationVelocity = [Math]::Round(([double]$work.citedByCount / [double]$age), 2)
    $work._matches = $matches
    $work._primaryScores = $null
    $work._categorySet = $null
    if (-not [string]::IsNullOrWhiteSpace([string]$work.doi)) {
        $doiMap[[string]$work.doi] = [string]$work.openalexId
    }

    $finalWork = [pscustomobject][ordered]@{
        openalexId = $work.openalexId
        doi = $work.doi
        title = $work.title
        publicationYear = $work.publicationYear
        publicationDate = $work.publicationDate
        authors = @($work.authors)
        authorLine = $work.authorLine
        journal = $work.journal
        type = $work.type
        language = $work.language
        citedByCount = $work.citedByCount
        citationVelocity = $citationVelocity
        isOpenAccess = $work.isOpenAccess
        oaStatus = $work.oaStatus
        oaUrl = $work.oaUrl
        landingPageUrl = $work.landingPageUrl
        abstract = $work.abstract
        topics = @($work.topics)
        volume = $work.volume
        issue = $work.issue
        firstPage = $work.firstPage
        lastPage = $work.lastPage
        openAlexUrl = $work.openAlexUrl
        categories = @($categories)
        primaryCategory = $primaryCategory
        evidenceFit = $evidenceFit
        matchedQueries = @($matches)
    }
    [void]$works.Add($finalWork)
    $worksByPrimary[$primaryCategory] = [int]$worksByPrimary[$primaryCategory] + 1
}

$worksArray = @($works | Sort-Object @{ Expression = { $_.citedByCount }; Descending = $true }, @{ Expression = { $_.publicationYear }; Descending = $true })
$worksPayload = [ordered]@{
    meta = [ordered]@{
        snapshotDate = $taxonomy.project.snapshotDate
        snapshotYear = $snapshotYear
        source = $taxonomy.project.source
        retrievedAt = $rawMeta.retrievedAt
        totalWorks = $worksArray.Count
        taxonomyVersion = Get-FileSha256 -Path $TaxonomyPath
    }
    works = $worksArray
}
Write-JsonFile -Path $WorksPath -Object $worksPayload -Depth 30
$worksHash = Get-FileSha256 -Path $WorksPath

$categoryStats = New-Object System.Collections.ArrayList
foreach ($category in $taxonomy.categories) {
    $matched = @($worksArray | Where-Object { $_.categories -contains $category.id })
    $primary = @($worksArray | Where-Object { $_.primaryCategory -eq $category.id })
    $coreMatched = @($matched | Where-Object {
        @($_.matchedQueries | Where-Object { $_.categoryId -eq $category.id -and $_.role -eq "core" }).Count -gt 0
    })
    $oaMatched = @($matched | Where-Object { $_.isOpenAccess -eq $true })
    $velocities = @($matched | ForEach-Object { [double]$_.citationVelocity } | Sort-Object)
    $medianVelocity = if ($velocities.Count -gt 0) { [double]$velocities[[Math]::Floor(($velocities.Count - 1) / 2.0)] } else { 0.0 }
    $years = @($matched | ForEach-Object { [int]$_.publicationYear } | Sort-Object)
    $medianYear = if ($years.Count -gt 0) { [int]$years[[Math]::Floor(($years.Count - 1) / 2.0)] } else { 0 }
    [void]$categoryStats.Add([ordered]@{
        id = $category.id
        name = $category.name
        shortName = $category.shortName
        englishName = $category.englishName
        color = $category.color
        definition = $category.definition
        boundary = $category.boundary
        matchedCount = $matched.Count
        primaryCount = $primary.Count
        coreMatchedCount = $coreMatched.Count
        mechanismOnlyMatchedCount = $matched.Count - $coreMatched.Count
        openAccessCount = $oaMatched.Count
        openAccessShare = if ($matched.Count -gt 0) { [Math]::Round(100.0 * $oaMatched.Count / $matched.Count, 1) } else { 0.0 }
        totalCitations = [int](($matched | Measure-Object -Property citedByCount -Sum).Sum)
        medianCitationVelocity = [Math]::Round($medianVelocity, 2)
        medianPublicationYear = $medianYear
    })
}

$yearList = @($worksArray | ForEach-Object { [int]$_.publicationYear } | Sort-Object -Unique)
$minYear = if ($yearList.Count -gt 0) { [int]$yearList[0] } else { $snapshotYear }
$maxYear = if ($yearList.Count -gt 0) { [int]$yearList[-1] } else { $snapshotYear }
$years = @()
for ($year = $minYear; $year -le $maxYear; $year++) {
    $values = [ordered]@{}
    foreach ($category in $taxonomy.categories) {
        $values[$category.id] = @($worksArray | Where-Object { $_.primaryCategory -eq $category.id -and $_.publicationYear -eq $year }).Count
    }
    $years += [ordered]@{ year = $year; values = $values }
}

$venueGroups = @($worksArray | Group-Object -Property journal | Sort-Object @{ Expression = "Count"; Descending = $true }, @{ Expression = "Name"; Descending = $false } | Select-Object -First 15)
$topVenues = New-Object System.Collections.ArrayList
foreach ($group in $venueGroups) {
    [void]$topVenues.Add([ordered]@{
        journal = [string]$group.Name
        count = [int]$group.Count
        primaryCategories = @($group.Group | ForEach-Object { $_.primaryCategory } | Sort-Object -Unique)
    })
}

$languageGroups = @($worksArray | Group-Object -Property language | Sort-Object @{ Expression = "Count"; Descending = $true })
$languages = New-Object System.Collections.ArrayList
foreach ($group in $languageGroups) {
    [void]$languages.Add([ordered]@{
        language = [string]$group.Name
        count = [int]$group.Count
        share = if ($worksArray.Count -gt 0) { [Math]::Round(100.0 * $group.Count / $worksArray.Count, 1) } else { 0.0 }
    })
}

$topicCounter = @{}
foreach ($work in $worksArray) {
    foreach ($topic in @($work.topics)) {
        if (-not $topicCounter.ContainsKey($topic)) { $topicCounter[$topic] = 0 }
        $topicCounter[$topic] = [int]$topicCounter[$topic] + 1
    }
}
$topTopics = @($topicCounter.GetEnumerator() | Sort-Object @{ Expression = "Value"; Descending = $true }, @{ Expression = "Key"; Descending = $false } | Select-Object -First 7)
$topicMatrix = New-Object System.Collections.ArrayList
foreach ($entry in $topTopics) {
    $row = [ordered]@{ topic = [string]$entry.Key; total = [int]$entry.Value; values = [ordered]@{} }
    foreach ($category in $taxonomy.categories) {
        $row.values[$category.id] = @($worksArray | Where-Object { $_.primaryCategory -eq $category.id -and $_.topics -contains [string]$entry.Key }).Count
    }
    [void]$topicMatrix.Add($row)
}

$allVelocities = @($worksArray | ForEach-Object { [double]$_.citationVelocity } | Sort-Object)
$medianVelocityAll = if ($allVelocities.Count -gt 0) {
    if ($allVelocities.Count % 2 -eq 1) {
        $allVelocities[[int](($allVelocities.Count - 1) / 2)]
    } else {
        ($allVelocities[[int]($allVelocities.Count / 2) - 1] + $allVelocities[[int]($allVelocities.Count / 2)]) / 2.0
    }
} else { 0.0 }

$queryStats = New-Object System.Collections.ArrayList
foreach ($query in $queryMetadata) {
    $uniqueHits = 0
    if ($queryUniqueHits.ContainsKey($query.queryId)) { $uniqueHits = $queryUniqueHits[$query.queryId].Count }
    [void]$queryStats.Add([ordered]@{
        queryId = $query.queryId
        categoryId = $query.categoryId
        categoryName = $query.categoryName
        role = $query.role
        text = $query.text
        rationale = $query.rationale
        reportedTotal = [int]$query.reportedTotal
        retrieved = [int]$query.retrieved
        uniqueWorks = [int]$uniqueHits
    })
}

$topWorks = New-Object System.Collections.ArrayList
foreach ($work in @($worksArray | Sort-Object @{ Expression = { $_.citationVelocity }; Descending = $true }, @{ Expression = { $_.citedByCount }; Descending = $true } | Select-Object -First 10)) {
    [void]$topWorks.Add([ordered]@{
        openalexId = $work.openalexId
        title = $work.title
        publicationYear = $work.publicationYear
        citedByCount = $work.citedByCount
        citationVelocity = $work.citationVelocity
        primaryCategory = $work.primaryCategory
        journal = $work.journal
    })
}

$analysis = [ordered]@{
    generatedAt = [datetime]::UtcNow.ToString("o")
    snapshotDate = $taxonomy.project.snapshotDate
    snapshotYear = $snapshotYear
    corpus = [ordered]@{
        workCount = $worksArray.Count
        rawRecordCount = $rawRecordCount
        duplicateRecordsRemoved = $rawRecordCount - $retractedExcluded - $worksArray.Count
        retractedExcluded = $retractedExcluded
        queryCount = $queryStats.Count
        venueCount = @($worksArray | ForEach-Object { $_.journal } | Sort-Object -Unique).Count
        minPublicationYear = $minYear
        maxPublicationYear = $maxYear
        openAccessCount = @($worksArray | Where-Object { $_.isOpenAccess -eq $true }).Count
        openAccessShare = if ($worksArray.Count -gt 0) { [Math]::Round(100.0 * @($worksArray | Where-Object { $_.isOpenAccess -eq $true }).Count / $worksArray.Count, 1) } else { 0.0 }
        reviewCount = @($worksArray | Where-Object { $_.type -eq "review" }).Count
        articleCount = @($worksArray | Where-Object { $_.type -ne "review" }).Count
        coreFitCount = @($worksArray | Where-Object { $_.evidenceFit -eq "core" }).Count
        mechanismFitCount = @($worksArray | Where-Object { $_.evidenceFit -eq "mechanism" }).Count
        totalCitations = [int](($worksArray | Measure-Object -Property citedByCount -Sum).Sum)
        medianCitations = 0.0
        medianCitationVelocity = [Math]::Round([double]$medianVelocityAll, 2)
        meanAuthors = 0.0
    }
    categories = @($categoryStats)
    publicationTrend = @($years)
    topVenues = @($topVenues)
    languages = @($languages)
    topicMatrix = @($topicMatrix)
    queryStats = @($queryStats)
    topWorksByVelocity = @($topWorks)
    indicators = [ordered]@{
        citationVelocity = "cited_by_count / max(1, snapshotYear - publication_year + 1)"
        openAccessShare = "OpenAlex is_oa=true / matched works"
        primaryCategory = "Highest matched query relevance_score; taxonomy order breaks ties"
    }
}

$citationList = @($worksArray | ForEach-Object { [double]$_.citedByCount } | Sort-Object)
if ($citationList.Count -gt 0) {
    if ($citationList.Count % 2 -eq 1) {
        $analysis["corpus"]["medianCitations"] = [double]$citationList[[int](($citationList.Count - 1) / 2)]
    } else {
        $analysis["corpus"]["medianCitations"] = ($citationList[[int]($citationList.Count / 2) - 1] + $citationList[[int]($citationList.Count / 2)]) / 2.0
    }
}
$authorCounts = @($worksArray | ForEach-Object { @($_.authors).Count } | Sort-Object)
if ($authorCounts.Count -gt 0) {
    $analysis["corpus"]["meanAuthors"] = [Math]::Round((($authorCounts | Measure-Object -Sum).Sum / [double]$authorCounts.Count), 2)
}
Write-JsonFile -Path $AnalysisPath -Object $analysis -Depth 30

$invocation = [ordered]@{
    skillName = "fertilizer-evidence-atlas"
    skillPath = ".agent/skills/fertilizer-evidence-atlas/SKILL.md"
    invokedAt = [datetime]::UtcNow.ToString("o")
    mode = if ($Refresh) { "refresh_and_analyze" } else { "analyze_snapshot" }
    projectRoot = $ProjectRoot
    inputSource = if ($Refresh) { "OpenAlex Works API via headless Edge" } else { "data/raw/openalex-corpus.json" }
    perPage = $effectivePerPage
    queryCount = $queryStats.Count
    queryTexts = @($queryStats | ForEach-Object { $_.text })
    outputs = @($WorksPath, $AnalysisPath, $QualityPath, $InvocationPath)
}
Write-JsonFile -Path $InvocationPath -Object $invocation -Depth 12

function Escape-CsvValue {
    param([AllowNull()][string]$Value)
    if ($null -eq $Value) { return "" }
    return $Value -replace "`r?`n", " "
}

$csvRows = New-Object System.Collections.ArrayList
foreach ($work in $worksArray) {
    [void]$csvRows.Add([pscustomobject]@{
        openalex_id = $work.openalexId
        doi = $work.doi
        title = Escape-CsvValue $work.title
        year = $work.publicationYear
        authors = Escape-CsvValue $work.authorLine
        journal = Escape-CsvValue $work.journal
        type = $work.type
        language = $work.language
        is_open_access = $work.isOpenAccess
        oa_status = $work.oaStatus
        cited_by_count = $work.citedByCount
        citation_velocity = $work.citationVelocity
        primary_technology = $work.primaryCategory
        technology_tags = ($work.categories -join ";")
        evidence_fit = $work.evidenceFit
        matched_queries = (@($work.matchedQueries | ForEach-Object { $_.queryId }) -join ";")
        abstract = Escape-CsvValue $work.abstract
        openalex_url = $work.openAlexUrl
        doi_url = if ($work.doi) { "https://doi.org/$($work.doi)" } else { "" }
    })
}
$csvPath = Join-Path $ExportDir "literature-library.csv"
Write-Utf8NoBom -Path $csvPath -Text (($csvRows | ConvertTo-Csv -NoTypeInformation) -join "`n")

function Convert-ToBibText {
    param([string]$Value)
    if ($null -eq $Value) { return "" }
    return $Value.Replace("{", "\{").Replace("}", "\}")
}

$bibLines = New-Object System.Collections.ArrayList
$usedCiteKeys = New-Object System.Collections.Generic.HashSet[string]
foreach ($work in $worksArray) {
    $firstAuthor = "openalex"
    if (@($work.authors).Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string]$work.authors[0])) {
        $firstAuthor = (([string]$work.authors[0]) -split "\s+")[-1]
    }
    $cleanAuthor = ($firstAuthor -replace "[^A-Za-z0-9]", "").ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($cleanAuthor)) { $cleanAuthor = "author" }
    $suffix = ($work.openalexId -replace "^W", "")
    $baseKey = "$cleanAuthor$($work.publicationYear)_$suffix"
    $citeKey = $baseKey
    $counter = 1
    while ($usedCiteKeys.Contains($citeKey)) {
        $counter++
        $citeKey = "${baseKey}_$counter"
    }
    [void]$usedCiteKeys.Add($citeKey)
    [void]$bibLines.Add("@article{$citeKey,")
    [void]$bibLines.Add("  title = {$((Convert-ToBibText $work.title))},")
    [void]$bibLines.Add("  author = {$((Convert-ToBibText ($work.authors -join " and ")))},")
    [void]$bibLines.Add("  journal = {$((Convert-ToBibText $work.journal))},")
    [void]$bibLines.Add("  year = {$($work.publicationYear)},")
    if ($work.volume) { [void]$bibLines.Add("  volume = {$($work.volume)},") }
    if ($work.issue) { [void]$bibLines.Add("  number = {$($work.issue)},") }
    if ($work.firstPage) { [void]$bibLines.Add("  pages = {$($work.firstPage)--$($work.lastPage)},") }
    if ($work.doi) { [void]$bibLines.Add("  doi = {$($work.doi)},") }
    [void]$bibLines.Add("  url = {$($work.openAlexUrl)}")
    [void]$bibLines.Add("}")
    [void]$bibLines.Add("")
}
$bibPath = Join-Path $ExportDir "literature-library.bib"
Write-Utf8NoBom -Path $bibPath -Text ($bibLines -join "`n")

$risLines = New-Object System.Collections.ArrayList
foreach ($work in $worksArray) {
    [void]$risLines.Add("TY  - JOUR")
    [void]$risLines.Add("TI  - $($work.title)")
    foreach ($author in @($work.authors)) {
        [void]$risLines.Add("AU  - $author")
    }
    [void]$risLines.Add("JO  - $($work.journal)")
    [void]$risLines.Add("PY  - $($work.publicationYear)")
    if ($work.volume) { [void]$risLines.Add("VL  - $($work.volume)") }
    if ($work.issue) { [void]$risLines.Add("IS  - $($work.issue)") }
    if ($work.firstPage) { [void]$risLines.Add("SP  - $($work.firstPage)") }
    if ($work.lastPage) { [void]$risLines.Add("EP  - $($work.lastPage)") }
    if ($work.doi) { [void]$risLines.Add("DO  - $($work.doi)") }
    [void]$risLines.Add("UR  - $($work.openAlexUrl)")
    [void]$risLines.Add("ER  - ")
    [void]$risLines.Add("")
}
$risPath = Join-Path $ExportDir "literature-library.ris"
Write-Utf8NoBom -Path $risPath -Text ($risLines -join "`n")

$displayWorks = New-Object System.Collections.ArrayList
foreach ($work in $worksArray) {
    $abstractText = [string]$work.abstract
    if ($abstractText.Length -gt 1400) {
        $abstractText = $abstractText.Substring(0, 1397) + "..."
    }
    [void]$displayWorks.Add([ordered]@{
        id = $work.openalexId
        doi = $work.doi
        title = $work.title
        year = $work.publicationYear
        authors = $work.authorLine
        authorList = @($work.authors)
        journal = $work.journal
        type = $work.type
        language = $work.language
        citations = $work.citedByCount
        velocity = $work.citationVelocity
        oa = $work.isOpenAccess
        oaStatus = $work.oaStatus
        oaUrl = $work.oaUrl
        openAlexUrl = $work.openAlexUrl
        doiUrl = if ($work.doi) { "https://doi.org/$($work.doi)" } else { "" }
        abstract = $abstractText
        topics = @($work.topics)
        categories = @($work.categories)
        primaryCategory = $work.primaryCategory
        fit = $work.evidenceFit
        matchedQueries = @($work.matchedQueries | ForEach-Object { $_.queryId })
    })
}
$dashboardPayload = [ordered]@{
    project = [ordered]@{
        title = $taxonomy.project.title
        shortTitle = $taxonomy.project.shortTitle
        snapshotDate = $taxonomy.project.snapshotDate
        source = $taxonomy.project.source
        description = $taxonomy.project.description
    }
    categories = @($categoryStats)
    analysis = $analysis
    works = @($displayWorks)
}
$libraryJs = "window.LIBRARY_DATA = " + ($dashboardPayload | ConvertTo-Json -Depth 30 -Compress) + ";`n"
$libraryJsPath = Join-Path $SiteDataDir "library.js"
Write-Utf8NoBom -Path $libraryJsPath -Text $libraryJs

Copy-Item -LiteralPath $csvPath -Destination (Join-Path $SiteDownloadDir "literature-library.csv") -Force
Copy-Item -LiteralPath $bibPath -Destination (Join-Path $SiteDownloadDir "literature-library.bib") -Force
Copy-Item -LiteralPath $risPath -Destination (Join-Path $SiteDownloadDir "literature-library.ris") -Force

$openAlexIds = @($worksArray | ForEach-Object { $_.openalexId })
$duplicateIds = @($openAlexIds | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
$nonEmptyDois = @($worksArray | ForEach-Object { $_.doi } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
$duplicateDois = @($nonEmptyDois | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
$malformedDois = @($nonEmptyDois | Where-Object { $_ -notmatch "^10\.\d{4,9}/\S+$" })
$missingTitles = @($worksArray | Where-Object { [string]::IsNullOrWhiteSpace($_.title) }).Count
$invalidYears = @($worksArray | Where-Object { $_.publicationYear -lt [int]$taxonomy.filters.fromDate.Substring(0, 4) -or $_.publicationYear -gt [int]$taxonomy.filters.toDate.Substring(0, 4) }).Count
$retractedInFinal = @($worksArray | Where-Object { $_.isRetracted -eq $true }).Count
$emptyQueries = @($queryStats | Where-Object { $_.retrieved -eq 0 } | ForEach-Object { $_.queryId })
$dashboardExists = Test-Path -LiteralPath $libraryJsPath
$dashboardIds = @()
if ($dashboardExists) {
    $dashboardIds = @($dashboardPayload.works | ForEach-Object { $_.id })
}
$missingDashboardIds = @($openAlexIds | Where-Object { $dashboardIds -notcontains $_ })
$manifestHashValid = ($worksHash -eq (Get-FileSha256 -Path $WorksPath))

$gates = [ordered]@{
    corpusNotEmpty = ($worksArray.Count -gt 0)
    openAlexIdsUnique = ($duplicateIds.Count -eq 0)
    doisUnique = ($duplicateDois.Count -eq 0)
    titlesPresent = ($missingTitles -eq 0)
    yearsInWindow = ($invalidYears -eq 0)
    retractedExcluded = ($retractedInFinal -eq 0)
    doisWellFormed = ($malformedDois.Count -eq 0)
    everyQueryReturnedResults = ($emptyQueries.Count -eq 0)
    manifestHashMatches = $manifestHashValid
    dashboardContainsEveryWork = ($dashboardExists -and $missingDashboardIds.Count -eq 0)
}
$passed = @($gates.GetEnumerator() | Where-Object { $_.Value -eq $false }).Count -eq 0
$quality = [ordered]@{
    generatedAt = [datetime]::UtcNow.ToString("o")
    status = if ($passed) { "passed" } else { "failed" }
    gates = $gates
    summary = [ordered]@{
        works = $worksArray.Count
        rawRecords = $rawRecordCount
        duplicatesRemoved = $rawRecordCount - $retractedExcluded - $worksArray.Count
        retractedExcluded = $retractedExcluded
        duplicateOpenAlexIds = $duplicateIds.Count
        duplicateDois = $duplicateDois.Count
        malformedDois = $malformedDois.Count
        missingTitles = $missingTitles
        invalidYears = $invalidYears
        emptyQueries = $emptyQueries.Count
    }
    issues = [ordered]@{
        duplicateIds = @($duplicateIds)
        duplicateDois = @($duplicateDois)
        malformedDois = @($malformedDois)
        emptyQueries = @($emptyQueries)
        missingDashboardIds = @($missingDashboardIds)
    }
    hashes = [ordered]@{
        rawSnapshotSha256 = Get-FileSha256 -Path $RawPath
        processedWorksSha256 = $worksHash
        taxonomySha256 = Get-FileSha256 -Path $TaxonomyPath
        dashboardDataSha256 = Get-FileSha256 -Path $libraryJsPath
        hashAlgorithm = "SHA-256"
    }
    gateDefinitions = [ordered]@{}
}
Write-JsonFile -Path $QualityPath -Object $quality -Depth 20

if (-not $passed) {
    $failedGates = @($gates.GetEnumerator() | Where-Object { $_.Value -eq $false } | ForEach-Object { $_.Key }) -join ", "
    throw "Quality gates failed: $failedGates. See $QualityPath"
}

Write-Host ""
Write-Host ("Pipeline complete: {0} unique works; {1} queries; hash {2}" -f $worksArray.Count, $queryStats.Count, $worksHash.Substring(0, 12))
Write-Host ("Dashboard data: {0}" -f $libraryJsPath)
Write-Host ("Quality status: {0}" -f $quality.status)

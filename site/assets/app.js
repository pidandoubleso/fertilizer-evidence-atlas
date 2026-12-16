(function () {
  "use strict";

  const DATA = window.LIBRARY_DATA;
  if (!DATA) {
    document.body.innerHTML = '<main style="padding:40px;font-family:sans-serif"><h1>数据尚未生成</h1><p>请先运行仓库中的文献图谱工作流。</p></main>';
    return;
  }

  const categories = DATA.categories || [];
  const analysis = DATA.analysis || {};
  const corpus = analysis.corpus || {};
  const works = DATA.works || [];
  const categoryMap = Object.fromEntries(categories.map((category) => [category.id, category]));
  const queryTextMap = Object.fromEntries((analysis.queryStats || []).map((query) => [query.queryId, query.text]));
  const numberFormat = new Intl.NumberFormat("zh-CN");
  const pageSize = 12;

  const state = {
    query: "",
    category: "all",
    fit: "all",
    oaOnly: false,
    sort: "citations",
    visible: pageSize
  };

  function byId(id) {
    return document.getElementById(id);
  }

  function escapeHtml(value) {
    return String(value ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#039;");
  }

  function escapeXml(value) {
    return escapeHtml(value);
  }

  function safeUrl(value) {
    try {
      const parsed = new URL(String(value || ""));
      if (parsed.protocol === "https:" || parsed.protocol === "http:") return parsed.href;
    } catch (_) {
      return "";
    }
    return "";
  }

  function compactNumber(value) {
    return numberFormat.format(Number(value || 0));
  }

  function niceMaximum(value) {
    if (!Number.isFinite(value) || value <= 0) return 5;
    const power = Math.pow(10, Math.floor(Math.log10(value)));
    const fraction = value / power;
    let niceFraction;
    if (fraction <= 1) niceFraction = 1;
    else if (fraction <= 2) niceFraction = 2;
    else if (fraction <= 5) niceFraction = 5;
    else niceFraction = 10;
    return niceFraction * power;
  }

  function categoryName(id, short) {
    const category = categoryMap[id];
    if (!category) return id;
    return short ? category.shortName : category.name;
  }

  function initTheme() {
    const button = byId("themeToggle");
    let saved = "";
    try {
      saved = localStorage.getItem("fertilizer-atlas-theme") || "";
    } catch (_) {
      saved = "";
    }
    if (saved === "dark") document.documentElement.dataset.theme = "dark";
    button.addEventListener("click", function () {
      const next = document.documentElement.dataset.theme === "dark" ? "light" : "dark";
      if (next === "dark") document.documentElement.dataset.theme = "dark";
      else delete document.documentElement.dataset.theme;
      try {
        localStorage.setItem("fertilizer-atlas-theme", next);
      } catch (_) {
        /* Theme still applies when storage is unavailable. */
      }
    });
  }

  function renderHero() {
    byId("snapshotMeta").textContent =
      "快照 " + DATA.project.snapshotDate + " · " + corpus.queryCount + " 个检索式 · " +
      corpus.minPublicationYear + "—" + corpus.maxPublicationYear;

    const stats = [
      { value: compactNumber(corpus.workCount), label: "唯一文献记录" },
      { value: compactNumber(corpus.queryCount), label: "检索式与来源记录" },
      { value: compactNumber(corpus.venueCount), label: "识别出的期刊/来源" },
      { value: Number(corpus.openAccessShare || 0).toFixed(1) + "%", label: "开放获取文献占比" },
      { value: Number(corpus.medianCitationVelocity || 0).toFixed(2), label: "引文速度中位数 / 年" }
    ];
    byId("heroStats").innerHTML = stats.map((stat) =>
      '<div class="stat"><strong>' + escapeHtml(stat.value) + '</strong><span>' + escapeHtml(stat.label) + '</span></div>'
    ).join("");

    const topMatched = categories.slice().sort((a, b) => b.matchedCount - a.matchedCount)[0];
    if (topMatched) {
      byId("heroLead").textContent =
        "本项目把五个行业技术名称转换为可核验的学术检索透镜，在 " +
        corpus.minPublicationYear + "—" + corpus.maxPublicationYear + " 年的 OpenAlex 样本中整理出 " +
        corpus.workCount + " 篇唯一记录；其中“" + topMatched.shortName + "”透镜的交叉命中最多。所有指标都附带分母、方法与限制。";
    }
  }

  function renderInsights() {
    const topMatched = categories.slice().sort((a, b) => b.matchedCount - a.matchedCount)[0] || {};
    const topOpen = categories.slice().sort((a, b) => b.openAccessShare - a.openAccessShare)[0] || {};
    const topTopic = (analysis.topicMatrix || [])[0] || {};
    const insights = [
      {
        label: "样本覆盖最多",
        text: topMatched.shortName + "：交叉命中 " + topMatched.matchedCount + " 篇，主透镜 " + topMatched.primaryCount + " 篇"
      },
      {
        label: "开放获取率最高",
        text: topOpen.shortName + "：匹配文献中 " + Number(topOpen.openAccessShare || 0).toFixed(1) + "% 为 OA"
      },
      {
        label: "最高频主题",
        text: (topTopic.topic || "暂无") + "：出现于 " + (topTopic.total || 0) + " 篇记录"
      }
    ];
    byId("insightBand").innerHTML = insights.map((item) =>
      '<div class="insight"><small>' + escapeHtml(item.label) + '</small><strong>' + escapeHtml(item.text) + '</strong></div>'
    ).join("");
  }

  function renderCategoryCards() {
    const container = byId("categoryGrid");
    container.innerHTML = categories.map((category, index) =>
      '<button type="button" class="category-card' + (state.category === category.id ? " is-active" : "") +
      '" data-category="' + escapeHtml(category.id) + '" style="--cat-color:' + escapeHtml(category.color) + '" aria-pressed="' +
      (state.category === category.id ? "true" : "false") + '">' +
        '<span class="category-index">LENS ' + String(index + 1).padStart(2, "0") + '</span>' +
        '<h3>' + escapeHtml(category.name) + '</h3>' +
        '<p class="category-en">' + escapeHtml(category.englishName) + '</p>' +
        '<p class="category-definition">' + escapeHtml(category.definition) + '</p>' +
        '<div class="category-metrics">' +
          '<span><strong>' + category.matchedCount + '</strong>交叉命中</span>' +
          '<span><strong>' + category.openAccessShare.toFixed(1) + '%</strong>开放获取</span>' +
          '<span><strong>' + category.coreMatchedCount + '</strong>直接主题</span>' +
          '<span><strong>' + category.medianCitationVelocity.toFixed(2) + '</strong>引文速度</span>' +
        '</div>' +
        '<span class="card-cta">点击筛选该透镜 →</span>' +
      '</button>'
    ).join("");

    container.querySelectorAll(".category-card").forEach((button) => {
      button.addEventListener("click", function () {
        const selected = button.dataset.category;
        state.category = state.category === selected ? "all" : selected;
        state.visible = pageSize;
        byId("categoryFilter").value = state.category;
        renderCategoryCards();
        renderLibrary();
        byId("library").scrollIntoView({ behavior: "smooth", block: "start" });
      });
    });
  }

  function renderTrend() {
    const container = byId("trendChart");
    const legend = byId("trendLegend");
    const allTrend = analysis.publicationTrend || [];
    const maxYear = corpus.maxPublicationYear;
    const minDisplayYear = Math.max(corpus.minPublicationYear, maxYear - 11);
    const trend = allTrend.filter((item) => item.year >= minDisplayYear);

    legend.innerHTML = categories.map((category) =>
      '<span class="legend-item" style="--cat-color:' + escapeHtml(category.color) + '"><i></i>' + escapeHtml(category.shortName) + '</span>'
    ).join("");

    if (!trend.length) {
      container.innerHTML = '<p class="empty-state">暂无年度数据。</p>';
      return;
    }

    const width = Math.max(320, Math.round(container.clientWidth || 960));
    const height = width < 560 ? 340 : 380;
    const margin = { top: 22, right: 8, bottom: 48, left: 42 };
    const innerWidth = width - margin.left - margin.right;
    const innerHeight = height - margin.top - margin.bottom;
    const totals = trend.map((item) => categories.reduce((sum, category) => sum + Number(item.values[category.id] || 0), 0));
    const yMax = niceMaximum(Math.max(4, ...totals) * 1.08);
    const yScale = (value) => margin.top + innerHeight - (value / yMax) * innerHeight;
    const step = innerWidth / trend.length;
    const barWidth = Math.min(34, Math.max(10, step * 0.64));
    const labelEvery = width < 520 ? 3 : 2;
    const ticks = 4;
    const parts = [
      '<svg viewBox="0 0 ' + width + ' ' + height + '" role="img" aria-labelledby="trendTitle trendDesc">',
      '<title id="trendTitle">近十二年五类技术主透镜的年度文献量</title>',
      '<desc id="trendDesc">按年份堆叠显示每个技术透镜作为主分类的唯一文献数。</desc>'
    ];

    for (let tick = 0; tick <= ticks; tick += 1) {
      const value = (yMax / ticks) * tick;
      const y = yScale(value);
      parts.push('<line class="grid-line" x1="' + margin.left + '" y1="' + y + '" x2="' + (width - margin.right) + '" y2="' + y + '"></line>');
      parts.push('<text x="' + (margin.left - 8) + '" y="' + (y + 4) + '" text-anchor="end">' + Math.round(value) + '</text>');
    }
    parts.push('<line class="axis-line" x1="' + margin.left + '" y1="' + (margin.top + innerHeight) + '" x2="' + (width - margin.right) + '" y2="' + (margin.top + innerHeight) + '"></line>');

    trend.forEach((item, index) => {
      const xCenter = margin.left + step * (index + 0.5);
      const x = xCenter - barWidth / 2;
      let cumulative = 0;
      categories.forEach((category) => {
        const value = Number(item.values[category.id] || 0);
        if (!value) return;
        const yTop = yScale(cumulative + value);
        const yBottom = yScale(cumulative);
        const barHeight = Math.max(1, yBottom - yTop);
        const title = item.year + " · " + category.name + "：" + value + " 篇";
        parts.push(
          '<rect class="bar-mark" x="' + x.toFixed(1) + '" y="' + yTop.toFixed(1) + '" width="' + barWidth.toFixed(1) +
          '" height="' + barHeight.toFixed(1) + '" rx="2" fill="' + escapeXml(category.color) + '"><title>' + escapeXml(title) + '</title></rect>'
        );
        cumulative += value;
      });
      if (index % labelEvery === 0 || index === trend.length - 1) {
        parts.push('<text x="' + xCenter.toFixed(1) + '" y="' + (height - 17) + '" text-anchor="middle">' + item.year + '</text>');
      }
    });

    parts.push('<text class="axis-label" x="' + margin.left + '" y="13">唯一文献数 / 篇</text>');
    parts.push("</svg>");
    container.innerHTML = parts.join("");
  }

  function renderVelocity() {
    const container = byId("velocityChart");
    const width = Math.max(320, Math.round(container.clientWidth || 520));
    const height = Math.max(270, categories.length * 48 + 56);
    const narrow = width < 520;
    const margin = { top: 18, right: narrow ? 28 : 42, bottom: 34, left: narrow ? 92 : 145 };
    const innerWidth = width - margin.left - margin.right;
    const innerHeight = height - margin.top - margin.bottom;
    const values = categories.map((category) => Number(category.medianCitationVelocity || 0));
    const xMax = niceMaximum(Math.max(1, ...values) * 1.2);
    const xScale = (value) => margin.left + (value / xMax) * innerWidth;
    const rowHeight = innerHeight / categories.length;
    const parts = [
      '<svg viewBox="0 0 ' + width + ' ' + height + '" role="img" aria-labelledby="velocityTitle velocityDesc">',
      '<title id="velocityTitle">五类技术透镜的引文速度中位数</title>',
      '<desc id="velocityDesc">点表示匹配文献篇均年引文的中位数，越靠右表示样本内引文速度越高。</desc>'
    ];

    for (let tick = 0; tick <= 4; tick += 1) {
      const value = (xMax / 4) * tick;
      const x = xScale(value);
      parts.push('<line class="grid-line" x1="' + x + '" y1="' + margin.top + '" x2="' + x + '" y2="' + (height - margin.bottom) + '"></line>');
      parts.push('<text x="' + x + '" y="' + (height - 11) + '" text-anchor="middle">' + value.toFixed(1) + '</text>');
    }

    categories.forEach((category, index) => {
      const y = margin.top + rowHeight * (index + 0.5);
      const x = xScale(Number(category.medianCitationVelocity || 0));
      const label = categoryName(category.id, true);
      parts.push('<text x="' + (margin.left - 10) + '" y="' + (y + 4) + '" text-anchor="end">' + escapeXml(label) + '</text>');
      parts.push('<line x1="' + margin.left + '" y1="' + y + '" x2="' + x.toFixed(1) + '" y2="' + y + '" stroke="' + escapeXml(category.color) + '" stroke-width="3" stroke-linecap="round"></line>');
      parts.push('<circle cx="' + x.toFixed(1) + '" cy="' + y + '" r="7" fill="' + escapeXml(category.color) + '" stroke="var(--surface)" stroke-width="3"><title>' +
        escapeXml(category.name + "：" + Number(category.medianCitationVelocity).toFixed(2) + " 次/年") + '</title></circle>');
      parts.push('<text class="value-label" x="' + (x + 11).toFixed(1) + '" y="' + (y - 10) + '">' + Number(category.medianCitationVelocity).toFixed(2) + '</text>');
    });
    parts.push('<text class="axis-label" x="' + margin.left + '" y="10">引文速度 / 次·年⁻¹</text>');
    parts.push("</svg>");
    container.innerHTML = parts.join("");
  }

  function renderOpenAccess() {
    byId("oaChart").innerHTML = categories.map((category) => {
      const total = Math.max(1, Number(category.matchedCount || 0));
      const openShare = Number(category.openAccessShare || 0);
      const openCount = Number(category.openAccessCount || 0);
      const closedCount = Math.max(0, total - openCount);
      return '<div class="oa-item">' +
        '<div class="oa-row-head"><span>' + escapeHtml(category.shortName) + '</span><strong>' + openShare.toFixed(1) + '%</strong></div>' +
        '<div class="oa-track" title="' + escapeHtml(category.name + "：OA " + openCount + " 篇，非 OA " + closedCount + " 篇") + '">' +
          '<span class="oa-open" style="width:' + openShare + '%"></span>' +
          '<span class="oa-closed" style="width:' + (100 - openShare) + '%"></span>' +
        '</div>' +
        '<div class="oa-caption">OA ' + openCount + ' 篇 · 非 OA ' + closedCount + ' 篇（分母 ' + total + '）</div>' +
      '</div>';
    }).join("");
  }

  function renderVenues() {
    const venues = (analysis.topVenues || []).slice(0, 8);
    const maxCount = Math.max(1, ...venues.map((venue) => Number(venue.count || 0)));
    byId("venueChart").innerHTML = venues.map((venue) =>
      '<div class="venue-row" title="' + escapeHtml(venue.journal + "：" + venue.count + " 篇") + '">' +
        '<span class="venue-name">' + escapeHtml(venue.journal) + '</span>' +
        '<span class="venue-track"><span class="venue-bar" style="width:' + ((venue.count / maxCount) * 100).toFixed(1) + '%"></span></span>' +
        '<span class="venue-count">' + venue.count + '</span>' +
      '</div>'
    ).join("");
  }

  function renderTopicMatrix() {
    const rows = analysis.topicMatrix || [];
    if (!rows.length) {
      byId("topicMatrix").innerHTML = '<p class="empty-state">暂无主题数据。</p>';
      return;
    }
    let maxCell = 1;
    rows.forEach((row) => categories.forEach((category) => {
      maxCell = Math.max(maxCell, Number(row.values[category.id] || 0));
    }));
    const parts = ['<div class="topic-matrix"><div class="matrix-head">OpenAlex 主题</div>'];
    categories.forEach((category) => parts.push('<div class="matrix-head">' + escapeHtml(category.shortName) + '</div>'));
    rows.forEach((row) => {
      parts.push('<div class="matrix-label" title="' + escapeHtml(row.topic + "；全样本 " + row.total + " 篇") + '">' + escapeHtml(row.topic) + '</div>');
      categories.forEach((category) => {
        const value = Number(row.values[category.id] || 0);
        const alpha = value ? Math.round(7 + (value / maxCell) * 42) : 0;
        parts.push('<div class="matrix-cell" style="--cell-color:' + escapeHtml(category.color) + ';--cell-alpha:' + alpha +
          '%" title="' + escapeHtml(row.topic + " × " + category.name + "：" + value + " 篇") + '">' + value + '</div>');
      });
    });
    parts.push("</div>");
    byId("topicMatrix").innerHTML = parts.join("");
  }

  function initCategoryFilter() {
    const select = byId("categoryFilter");
    select.innerHTML = '<option value="all">全部五个透镜</option>' + categories.map((category) =>
      '<option value="' + escapeHtml(category.id) + '">' + escapeHtml(category.name) + '</option>'
    ).join("");
  }

  function renderQueryTable() {
    const tbody = document.querySelector("#queryTable tbody");
    tbody.innerHTML = (analysis.queryStats || []).map((query) => {
      const category = categoryMap[query.categoryId] || { name: query.categoryId, color: "#24806b" };
      const roleLabel = query.role === "core" ? "直接主题" : "机制背景";
      return '<tr>' +
        '<td><span class="tag primary-tag" style="--tag-color:' + escapeHtml(category.color) + '">' + escapeHtml(category.shortName || category.name) + '</span></td>' +
        '<td><span class="role-badge ' + (query.role === "mechanism" ? "mechanism" : "") + '">' + roleLabel + '</span></td>' +
        '<td><code>' + escapeHtml(query.text) + '</code></td>' +
        '<td class="num">' + compactNumber(query.reportedTotal) + '</td>' +
        '<td class="num">' + compactNumber(query.retrieved) + '</td>' +
        '<td class="num">' + compactNumber(query.uniqueWorks) + '</td>' +
      '</tr>';
    }).join("");
  }

  function filterWorks() {
    const terms = state.query.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const filtered = works.filter((work) => {
      if (state.category !== "all" && !(work.categories || []).includes(state.category)) return false;
      if (state.fit !== "all" && work.fit !== state.fit) return false;
      if (state.oaOnly && !work.oa) return false;
      if (!terms.length) return true;
      const queryTexts = (work.matchedQueries || []).map((id) => queryTextMap[id] || "").join(" ");
      const haystack = [
        work.title,
        work.authors,
        work.journal,
        work.doi,
        work.id,
        ...(work.topics || []),
        ...(work.categories || []).map((id) => categoryName(id, false) + " " + categoryName(id, true)),
        queryTexts
      ].join(" ").toLowerCase();
      return terms.every((term) => haystack.includes(term));
    });

    filtered.sort((a, b) => {
      if (state.sort === "citations") return Number(b.citations) - Number(a.citations) || Number(b.year) - Number(a.year);
      if (state.sort === "velocity") return Number(b.velocity) - Number(a.velocity) || Number(b.citations) - Number(a.citations);
      if (state.sort === "year") return Number(b.year) - Number(a.year) || Number(b.citations) - Number(a.citations);
      return String(a.title || "").localeCompare(String(b.title || ""), "en");
    });
    return filtered;
  }

  function renderWorkCard(work) {
    const titleUrl = safeUrl(work.doiUrl) || safeUrl(work.oaUrl) || safeUrl(work.openAlexUrl);
    const categoryTags = (work.categories || []).map((id) => {
      const category = categoryMap[id] || { shortName: id, color: "#24806b" };
      return '<span class="tag' + (id === work.primaryCategory ? " primary-tag" : "") + '" style="--tag-color:' +
        escapeHtml(category.color) + '" title="' + (id === work.primaryCategory ? "主透镜" : "交叉透镜") + '">' +
        escapeHtml(category.shortName) + '</span>';
    }).join("");
    const fitTag = '<span class="tag neutral">' + (work.fit === "core" ? "直接主题" : "机制背景") + '</span>';
    const typeTag = work.type === "review" ? '<span class="tag neutral">综述</span>' : "";
    const oaLabel = work.oa ? "OA · " + escapeHtml(work.oaStatus || "open") : "非 OA";
    const oaUrl = safeUrl(work.oaUrl);
    const oaMarkup = oaUrl && work.oa
      ? '<a class="oa-pill open" href="' + escapeHtml(oaUrl) + '" target="_blank" rel="noreferrer">' + oaLabel + '</a>'
      : '<span class="oa-pill">' + oaLabel + '</span>';
    const topics = (work.topics || []).slice(0, 3).join(" · ");
    const openAlexUrl = safeUrl(work.openAlexUrl);
    return '<article class="work-card">' +
      '<div class="work-year">' + escapeHtml(work.year) + '<small>发表年</small></div>' +
      '<div class="work-main">' +
        '<h3><a href="' + escapeHtml(titleUrl || "#") + '" target="_blank" rel="noreferrer">' + escapeHtml(work.title) + '</a></h3>' +
        '<p class="work-authors">' + escapeHtml(work.authors || "作者信息缺失") + '</p>' +
        '<p class="work-source"><em>' + escapeHtml(work.journal || "未识别来源") + '</em>' +
          (work.doi ? ' · DOI: ' + escapeHtml(work.doi) : "") + '</p>' +
        '<div class="work-tags">' + categoryTags + fitTag + typeTag + '</div>' +
        (topics ? '<p class="work-topics">OpenAlex 主题：' + escapeHtml(topics) + '</p>' : "") +
        (openAlexUrl ? '<p class="work-topics"><a href="' + escapeHtml(openAlexUrl) + '" target="_blank" rel="noreferrer">查看 OpenAlex 原始记录 ↗</a></p>' : "") +
      '</div>' +
      '<div class="work-metrics">' +
        '<div class="metric"><strong>' + compactNumber(work.citations) + '</strong><span>被引次数</span></div>' +
        '<div class="metric"><strong>' + Number(work.velocity || 0).toFixed(2) + '</strong><span>引文 / 年</span></div>' +
        oaMarkup +
      '</div>' +
    '</article>';
  }

  function describeFilters(matchCount) {
    const labels = [];
    if (state.category !== "all") labels.push("透镜：" + categoryName(state.category, false));
    if (state.fit !== "all") labels.push(state.fit === "core" ? "直接主题命中" : "仅机制背景");
    if (state.oaOnly) labels.push("仅开放获取");
    if (state.query.trim()) labels.push("关键词：“" + state.query.trim() + "”");
    return labels.length ? labels.join("；") + "。" : "当前显示全部样本。";
  }

  function renderLibrary() {
    const filtered = filterWorks();
    const visible = filtered.slice(0, state.visible);
    byId("resultCount").textContent = compactNumber(filtered.length);
    byId("activeFilterText").textContent = describeFilters(filtered.length);
    byId("workList").innerHTML = visible.length
      ? visible.map(renderWorkCard).join("")
      : '<div class="empty-state">没有同时满足当前条件的文献。可以放宽关键词、透镜或 OA 筛选。</div>';

    const remaining = Math.max(0, filtered.length - visible.length);
    const loadMore = byId("loadMore");
    loadMore.hidden = remaining === 0;
    loadMore.textContent = "加载更多文献（剩余 " + remaining + " 篇）";
    byId("paginationStatus").textContent =
      "显示 " + Math.min(visible.length, filtered.length) + " / " + filtered.length +
      " 篇 · 每页 " + pageSize + " 篇 · 样本总计 " + works.length + " 篇";
  }

  function bindLibraryControls() {
    byId("searchInput").addEventListener("input", function (event) {
      state.query = event.target.value;
      state.visible = pageSize;
      renderLibrary();
    });
    byId("categoryFilter").addEventListener("change", function (event) {
      state.category = event.target.value;
      state.visible = pageSize;
      renderCategoryCards();
      renderLibrary();
    });
    byId("fitFilter").addEventListener("change", function (event) {
      state.fit = event.target.value;
      state.visible = pageSize;
      renderLibrary();
    });
    byId("sortSelect").addEventListener("change", function (event) {
      state.sort = event.target.value;
      state.visible = pageSize;
      renderLibrary();
    });
    byId("oaFilter").addEventListener("change", function (event) {
      state.oaOnly = event.target.checked;
      state.visible = pageSize;
      renderLibrary();
    });
    byId("loadMore").addEventListener("click", function () {
      state.visible += pageSize;
      renderLibrary();
    });
    byId("resetFilters").addEventListener("click", function () {
      state.query = "";
      state.category = "all";
      state.fit = "all";
      state.oaOnly = false;
      state.sort = "citations";
      state.visible = pageSize;
      byId("searchInput").value = "";
      byId("categoryFilter").value = "all";
      byId("fitFilter").value = "all";
      byId("sortSelect").value = "citations";
      byId("oaFilter").checked = false;
      renderCategoryCards();
      renderLibrary();
    });
  }

  function initReveal() {
    const elements = document.querySelectorAll(".reveal");
    if (!("IntersectionObserver" in window)) {
      elements.forEach((element) => element.classList.add("is-visible"));
      return;
    }
    const observer = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.add("is-visible");
          observer.unobserve(entry.target);
        }
      });
    }, { threshold: 0.08 });
    elements.forEach((element) => observer.observe(element));
  }

  function redrawCharts() {
    renderTrend();
    renderVelocity();
  }

  let resizeTimer = null;
  window.addEventListener("resize", function () {
    window.clearTimeout(resizeTimer);
    resizeTimer = window.setTimeout(redrawCharts, 120);
  });

  initTheme();
  renderHero();
  renderInsights();
  initCategoryFilter();
  renderCategoryCards();
  renderTrend();
  renderVelocity();
  renderOpenAccess();
  renderVenues();
  renderTopicMatrix();
  renderQueryTable();
  bindLibraryControls();
  renderLibrary();
  initReveal();
})();

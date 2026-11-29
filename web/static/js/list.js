/* 餐廳列表（MVP 畫面 2）。 */

const listState = { meta: null, rows: [], genres: [], sort: 'distance' };

document.addEventListener('DOMContentLoaded', async () => {
  const banner = document.getElementById('backend-banner');
  try {
    const [meta, data] = await Promise.all([
      fetchJSON('/api/meta'),
      fetchJSON('/api/restaurants?sort=distance'),
    ]);
    listState.meta = meta;
    listState.rows = data.restaurants;
    listState.genres = data.genres;
    renderBackendBanner(meta);
    const summary = document.getElementById('dataset-summary');
    if (summary) {
      summary.textContent =
        `${meta.dataset.restaurants} 間餐廳・${meta.dataset.dishes} 道型別推論餐點`;
    }
    document.getElementById('light-note').innerHTML = ` <span class="badge">暫用權重・未校準</span> ${escapeHtml(meta.light_note || '')}`;

    const genreSelect = document.getElementById('genre');
    genreSelect.innerHTML = '<option value="">全部種類</option>'
      + data.genres.map((g) => `<option value="${escapeHtml(g.key)}">${escapeHtml(g.label)}</option>`).join('');

    document.getElementById('search').addEventListener('input', renderRows);
    genreSelect.addEventListener('change', renderRows);
    document.getElementById('light').addEventListener('change', renderRows);
    bindSortButtons();
    renderRows();
  } catch (error) {
    banner.className = 'banner-error';
    banner.textContent = `資料載入失敗：${error.message}`;
  }
});

function bindSortButtons() {
  const buttons = [
    { id: 'sort-distance', value: 'distance' },
    { id: 'sort-score', value: 'score' },
  ];
  buttons.forEach((entry) => {
    const button = document.getElementById(entry.id);
    if (!button) return;
    button.addEventListener('click', () => {
      listState.sort = entry.value;
      buttons.forEach((other) => {
        const el = document.getElementById(other.id);
        if (el) el.setAttribute('aria-pressed', other.value === entry.value ? 'true' : 'false');
      });
      renderRows();
    });
  });
}

function renderRows() {
  const needle = (document.getElementById('search').value || '').trim().toLowerCase();
  const light = document.getElementById('light').value;
  const genre = document.getElementById('genre').value;

  let rows = listState.rows.slice();
  if (needle) {
    rows = rows.filter((row) => `${row.name_zh} ${row.genre_zh} ${row.area}`.toLowerCase().includes(needle));
  }
  if (light) rows = rows.filter((row) => row.light.key === light);
  if (genre) rows = rows.filter((row) => row.genre === genre);

  if (listState.sort === 'score') {
    rows.sort((a, b) => ((b.composite ?? -1) - (a.composite ?? -1)) || (a.distance_m - b.distance_m));
  } else {
    rows.sort((a, b) => a.distance_m - b.distance_m);
  }

  document.getElementById('filter-count').textContent = `${rows.length} / ${listState.rows.length} 間`;
  document.getElementById('rows').innerHTML = rows.map((row) => {
    const top = (row.top_dishes || [])[0];
    const sub = top
      ? `${escapeHtml(row.light.label)} · 最推薦：${escapeHtml(top.meal_name_zh)}（推估・非店家實際菜單）`
      : `${escapeHtml(row.light.label)} · 最推薦：資料不足`;
    const score = row.composite === null ? '資料不足' : `分數 ${row.composite}`;
    return `<tr class="clickable" onclick="location.href='/detail/${encodeURIComponent(row.restaurant_id)}'">
      <td class="restlist__light">${lightDot(row.light)}</td>
      <td class="grow">
        <div class="restlist__titlerow">
          <span class="restlist__title">${escapeHtml(row.name_zh)}</span>
          <span class="restlist__score">${escapeHtml(score)}</span>
        </div>
        <div class="restlist__meta">${escapeHtml(row.genre_zh)}・${escapeHtml(priceLabel(row.price_tier))}・${escapeHtml(fmtDistance(row.distance_m))}</div>
        <div class="restlist__sub">${sub}</div>
      </td>
      <td class="restlist__chev">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 5l7 7-7 7"/></svg>
      </td>
    </tr>`;
  }).join('');
}

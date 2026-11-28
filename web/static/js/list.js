/* 餐廳列表（MVP 畫面 2）。 */

const listState = { meta: null, rows: [], genres: [] };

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
    document.getElementById('dataset-summary').textContent =
      `${meta.dataset.restaurants} 間餐廳・${meta.dataset.dishes} 道型別推論餐點`;
    document.getElementById('light-note').innerHTML = ` <span class="badge badge-estimated">暫用權重・未校準</span> ${escapeHtml(meta.light_note || '')}`;

    const genreSelect = document.getElementById('genre');
    genreSelect.innerHTML = '<option value="">全部種類</option>'
      + data.genres.map((g) => `<option value="${escapeHtml(g.key)}">${escapeHtml(g.label)}</option>`).join('');

    ['search', 'sort', 'light', 'genre'].forEach((id) => {
      const el = document.getElementById(id);
      el.addEventListener(id === 'search' ? 'input' : 'change', renderRows);
    });
    renderRows();
  } catch (error) {
    banner.className = 'banner banner-error';
    banner.textContent = `資料載入失敗：${error.message}`;
  }
});

function renderRows() {
  const needle = (document.getElementById('search').value || '').trim().toLowerCase();
  const sort = document.getElementById('sort').value;
  const light = document.getElementById('light').value;
  const genre = document.getElementById('genre').value;

  let rows = listState.rows.slice();
  if (needle) {
    rows = rows.filter((row) => `${row.name_zh} ${row.genre_zh} ${row.area}`.toLowerCase().includes(needle));
  }
  if (light) rows = rows.filter((row) => row.light.key === light);
  if (genre) rows = rows.filter((row) => row.genre === genre);

  if (sort === 'score') {
    rows.sort((a, b) => ((b.composite ?? -1) - (a.composite ?? -1)) || (a.distance_m - b.distance_m));
  } else if (sort === 'name') {
    rows.sort((a, b) => a.name_zh.localeCompare(b.name_zh, 'zh-Hant'));
  } else {
    rows.sort((a, b) => a.distance_m - b.distance_m);
  }

  document.getElementById('filter-count').textContent = `${rows.length} / ${listState.rows.length} 間`;
  document.getElementById('rows').innerHTML = rows.map((row) => {
    const top = (row.top_dishes || [])[0];
    return `<tr class="clickable" onclick="location.href='/detail/${encodeURIComponent(row.restaurant_id)}'">
      <td>${lightBadge(row.light)}</td>
      <td><strong>${escapeHtml(row.name_zh)}</strong><div class="small subtle">${escapeHtml(row.area)}</div></td>
      <td>${escapeHtml(row.genre_zh)}</td>
      <td>${escapeHtml(priceLabel(row.price_tier))}</td>
      <td>${escapeHtml(fmtDistance(row.distance_m))}</td>
      <td>${row.composite === null ? '資料不足' : row.composite}</td>
      <td>${top
        ? `${escapeHtml(top.meal_name_zh)} ${lightBadge(top.light)}<div class="small subtle">推估・非店家實際菜單</div>`
        : '<span class="small subtle">資料不足</span>'}</td>
    </tr>`;
  }).join('');
}

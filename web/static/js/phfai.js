/* PHFAI／取得缺口頁：分子 |A|、分母 |M|、PHFAI 值、資料覆蓋率與五項取得缺口。
 * 資料不足一律顯示字串（「資料不足」），不以 0 代替。
 * 所有數字來自引擎 src/nutriaccess/accessibility.py。 */

const phfaiState = { origin: null, patient: null };

document.addEventListener('DOMContentLoaded', async () => {
  const root = document.getElementById('phfai-root');
  try {
    const [meta, data] = await Promise.all([
      fetchJSON('/api/meta'),
      fetchJSON('/api/phfai'),
    ]);
    renderBackendBanner(meta);
    phfaiState.origin = data.origin.id;
    phfaiState.patient = data.patient.patient_id;
    document.getElementById('dataset-summary').textContent =
      `權重版本 ${data.weights_version}｜權重來源 ${data.weights_source}`;
    root.innerHTML = renderPhfai(meta, data);
    renderBackendBanner(meta);
    bindSelectors(data);
  } catch (error) {
    root.innerHTML = `<div class="banner banner-error">載入失敗：${escapeHtml(error.message)}</div>`;
  }
});

function bindSelectors(data) {
  const originSelect = document.getElementById('origin-select-phfai');
  const patientSelect = document.getElementById('patient-select');
  originSelect.addEventListener('change', () => reload(patientSelect.value, originSelect.value));
  patientSelect.addEventListener('change', () => reload(patientSelect.value, originSelect.value));
}

async function reload(patient, origin) {
  const root = document.getElementById('phfai-root');
  const meta = await fetchJSON('/api/meta');
  const data = await fetchJSON(`/api/phfai?patient=${encodeURIComponent(patient)}&origin=${encodeURIComponent(origin)}`);
  root.innerHTML = renderPhfai(meta, data);
  renderBackendBanner(meta);
  bindSelectors(data);
}

const GAP_ORDER = ['price', 'distance', 'choice', 'time', 'information'];

function gapCard(gap) {
  const computable = gap.computable !== false && gap.value !== null && gap.value !== undefined;
  const cls = computable ? 'ok' : 'insufficient_data';
  const display = computable ? escapeHtml(formatGap(gap)) : '<span class="badge badge-unknown">資料不足</span>';
  const extras = [];
  if (gap.code === 'choice' && data_excluded) {
    const parts = Object.keys(data_excluded)
      .filter((key) => key !== 'excluded_dishes' && data_excluded[key])
      .map((key) => `${key} ${data_excluded[key]}`);
    extras.push(`剔除分解：${parts.length ? parts.join('、') : '無'}`);
  }
  return `<div class="gap-item ${cls}">
    <div class="row" style="justify-content:space-between">
      <strong>${escapeHtml(gap.label_zh)}</strong>
      <span>${display}</span>
    </div>
    <div class="small subtle">${escapeHtml(gap.note || '')}</div>
    ${extras.length ? `<div class="small subtle" style="margin-top:4px">${extras.map(escapeHtml).join('｜')}</div>` : ''}
  </div>`;
}

let data_excluded = null;

function formatGap(gap) {
  const value = gap.value;
  if (value === null || value === undefined) return '資料不足';
  if (gap.code === 'price') return `${value >= 0 ? '+' : ''}${value} 價位級距`;
  if (gap.code === 'distance') return `${value >= 0 ? '+' : ''}${value} m`;
  if (gap.code === 'choice') return `${value.toFixed(1)} %`;
  if (gap.code === 'information') return `${(value * 100).toFixed(1)} %`;
  return `${value}`;
}

function renderPhfai(meta, data) {
  data_excluded = data.excluded_by_reason || {};
  const patient = data.patient || {};
  const coverage = data.coverage === null || data.coverage === undefined ? null : data.coverage;
  const dimCoverage = data.coverage_by_dimension || {};
  const dimLabels = {
    carbs: '碳水', sugar: '糖', fiber: '纖維', gi: 'GI', cooking: '烹調方式',
    price: '價位', distance: '距離', time: '供應時間',
  };
  const gaps = {};
  (data.gaps || []).forEach((gap) => { gaps[gap.code] = gap; });
  const phfaiValue = data.phfai === null || data.phfai === undefined ? '資料不足' : data.phfai.toFixed(2);

  return `
  <div id="backend-banner" class="banner banner-warn"></div>
  <h1>PHFAI／取得缺口</h1>
  <p class="subtle" style="margin-top:2px">
    PHFAI 衡量的是<b>生活圈內已收錄餐點的可近性比例</b>，不是糖尿病風險下降指數。
    所有數字由引擎 <code class="mono">src/nutriaccess/accessibility.py</code> 計算。
  </p>

  <div class="list-toolbar" style="margin-top:12px">
    <label class="check">起點
      <select id="origin-select-phfai">
        ${(data.origin_options || []).map((o) => `<option value="${escapeHtml(o.id)}"${o.id === data.origin.id ? ' selected' : ''}>${escapeHtml(o.name)}</option>`).join('')}
      </select>
    </label>
    <label class="check">模擬病歷
      <select id="patient-select">
        ${(data.patient_options || []).map((p) => `<option value="${escapeHtml(p.patient_id)}"${p.patient_id === patient.patient_id ? ' selected' : ''}>${escapeHtml(p.patient_id)}（${escapeHtml(p.group)}）</option>`).join('')}
      </select>
    </label>
    <span class="small subtle">半徑 ${data.radius_m} m｜權重版本 <code class="mono">${escapeHtml(data.weights_version)}</code></span>
  </div>

  <div class="grid-3" style="margin:16px 0">
    <div class="stat">
      <div class="k">分子｜符合條件的餐點 |A|</div>
      <div class="v">${data.numerator}</div>
      <div class="n">同時符合臨床硬限制與生活條件</div>
    </div>
    <div class="stat">
      <div class="k">分母｜已收錄餐點 |M|</div>
      <div class="v">${data.denominator}</div>
      <div class="n">生活圈內已收錄的餐點數（非餐廳數）</div>
    </div>
    <div class="stat">
      <div class="k">PHFAI</div>
      <div class="v">${escapeHtml(phfaiValue)}</div>
      <div class="n">${data.status === 'ok' ? '可計算' : '資料不足'}${data.low_coverage ? '・低覆蓋率' : ''}</div>
    </div>
  </div>

  <div class="panel">
    <h3 style="margin-top:0">資料覆蓋率</h3>
    <table>
      <tr><th>可評估覆蓋率</th><td>${coverage === null ? '資料不足' : `${(coverage * 100).toFixed(1)} %`}（可評估餐點 / 已收錄餐點）</td></tr>
      <tr><th>完整覆蓋率（五維度皆完整）</th><td>0.0 %（GI 恆未知 → 全部餐點皆為降級評估）</td></tr>
      ${Object.keys(dimCoverage).map((key) => `<tr><th>${escapeHtml(dimLabels[key] || key)} 維度可用率</th><td>${dimCoverage[key] === null ? '資料不足' : `${(dimCoverage[key] * 100).toFixed(1)} %`}</td></tr>`).join('')}
    </table>
    <p class="small subtle" style="margin-bottom:0">${escapeHtml(data.status_note || '')}</p>
  </div>

  <div class="panel">
    <h3 style="margin-top:0">五項取得缺口</h3>
    ${GAP_ORDER.map((code) => (gaps[code] ? gapCard(gaps[code]) : '')).join('')}
    <h3>硬限制／生活條件剔除統計</h3>
    <table>
      ${Object.keys(data_excluded || {}).map((key) => `<tr><th>${escapeHtml(key)}</th><td>${escapeHtml(String(data_excluded[key] ?? 0))}</td></tr>`).join('')}
    </table>
  </div>

  <div class="panel">
    <h3 style="margin-top:0">模擬情境（合成模擬病歷）</h3>
    <table>
      <tr><th>病歷</th><td>${escapeHtml(patient.patient_id)}｜${escapeHtml(patient.group || '')}｜年齡層 ${escapeHtml(patient.age_band || '')}</td></tr>
      <tr><th>說明</th><td>${escapeHtml(patient.synthetic_notice || '')}</td></tr>
      <tr><th>每餐醣類上限</th><td>${patient.carbs_limit_g_per_meal === null || patient.carbs_limit_g_per_meal === undefined ? '待確認（不套用篩選）' : `${patient.carbs_limit_g_per_meal} g/餐`}</td></tr>
      <tr><th>鈉上限</th><td>${patient.sodium_limit_mg === null || patient.sodium_limit_mg === undefined ? '待確認（不套用篩選）' : `${patient.sodium_limit_mg} mg/餐`}</td></tr>
      <tr><th>預算</th><td>${patient.budget_twd === null || patient.budget_twd === undefined ? '未設定' : `${patient.budget_twd} TWD（以 NTUFOOD 價位級距換算，非金額）`}</td></tr>
      <tr><th>步行距離上限</th><td>${patient.max_walk_m === null || patient.max_walk_m === undefined ? '未設定' : `${patient.max_walk_m} m`}</td></tr>
      <tr><th>過敏／禁忌</th><td>${(patient.allergies || []).length ? escapeHtml(patient.allergies.join('、')) : '未登錄（待確認）'}（硬限制先篩，不可被分數抵銷）</td></tr>
      <tr><th>起點</th><td>${escapeHtml(data.origin.name)}（${data.origin.lat}, ${data.origin.lng}）</td></tr>
      <tr><th>起點推導</th><td>${escapeHtml(data.origin.derivation || '')}</td></tr>
    </table>
    <p class="small subtle" style="margin-bottom:0">
      ${escapeHtml(data.disclaimer || '')}
    </p>
  </div>

  <div class="panel">
    <h3 style="margin-top:0">符合條件的餐點（型別推論・推估）</h3>
    <table>
      <thead><tr><th>菜名</th><th>型別</th><th>距離</th><th>燈號</th><th>加權分數</th></tr></thead>
      <tbody>
        ${(data.recommendations || []).map((d) => `<tr>
          <td>${escapeHtml(d.meal_name_zh)}</td>
          <td>${escapeHtml(d.genre_zh)}</td>
          <td>${d.distance_m === null ? '資料不足' : `${d.distance_m} m`}</td>
          <td>${lightBadge(d.light)}</td>
          <td>${d.composite === null ? '資料不足' : d.composite}</td>
        </tr>`).join('')}
      </tbody>
    </table>
    <p class="small subtle" style="margin-bottom:0">
      菜色為依店家名稱與型別推論之代表性餐點，非店家實際菜單；營養值為推估。
    </p>
  </div>`;
}

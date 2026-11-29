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
    root.innerHTML = renderPhfai(meta, data);
    renderBackendBanner(meta);
    bindSelectors(data);
  } catch (error) {
    root.innerHTML = `<div class="banner-error">載入失敗：${escapeHtml(error.message)}</div>`;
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
  const display = computable ? escapeHtml(formatGap(gap)) : '<span class="badge">資料不足</span>';
  const extras = [];
  if (gap.code === 'choice' && data_excluded) {
    const parts = Object.keys(data_excluded)
      .filter((key) => key !== 'excluded_dishes' && data_excluded[key])
      .map((key) => `${key} ${data_excluded[key]}`);
    extras.push(`剔除分解：${parts.length ? parts.join('、') : '無'}`);
  }
  return `<div class="gap-item">
    <div class="gap-item__head">
      <span class="gap-item__label">${escapeHtml(gap.label_zh)}</span>
      <span class="gap-item__value">${display}</span>
    </div>
    <div class="gap-item__note">${escapeHtml(gap.note || '')}</div>
    ${extras.length ? `<div class="gap-item__note" style="margin-top: 4px">${extras.map(escapeHtml).join('｜')}</div>` : ''}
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
  <div id="backend-banner" class="statement"></div>

  <div class="stack">

    <section class="card">
      <div class="card__title">PHFAI／取得缺口</div>
      <p class="lead" style="margin-top: 0">
        PHFAI 衡量的是<b>生活圈內已收錄餐點的可近性比例</b>，不是糖尿病風險下降指數。
        所有數字由引擎 <code class="mono">src/nutriaccess/accessibility.py</code> 計算。
      </p>
      <div class="row" style="margin-top: 10px">
        <span class="field" style="flex: 1 1 200px">
          <label class="field__label" for="origin-select-phfai">起點</label>
          <select id="origin-select-phfai">
            ${(data.origin_options || []).map((o) => `<option value="${escapeHtml(o.id)}"${o.id === data.origin.id ? ' selected' : ''}>${escapeHtml(o.name)}</option>`).join('')}
          </select>
        </span>
        <span class="field" style="flex: 1 1 200px">
          <label class="field__label" for="patient-select">模擬病歷</label>
          <select id="patient-select">
            ${(data.patient_options || []).map((p) => `<option value="${escapeHtml(p.patient_id)}"${p.patient_id === patient.patient_id ? ' selected' : ''}>${escapeHtml(p.patient_id)}（${escapeHtml(p.group)}）</option>`).join('')}
          </select>
        </span>
      </div>
      <p class="note" style="margin: 8px 0 0">半徑 ${data.radius_m} m｜權重版本 <code class="mono">${escapeHtml(data.weights_version)}</code></p>
    </section>

    <div class="statrow">
      <div class="stat">
        <div class="stat__k">分子｜符合條件的餐點 |A|</div>
        <div class="stat__v">${data.numerator}</div>
        <div class="stat__n">同時符合臨床硬限制與生活條件</div>
      </div>
      <div class="stat">
        <div class="stat__k">分母｜已收錄餐點 |M|</div>
        <div class="stat__v">${data.denominator}</div>
        <div class="stat__n">生活圈內已收錄的餐點數（非餐廳數）</div>
      </div>
      <div class="stat">
        <div class="stat__k">PHFAI</div>
        <div class="stat__v">${escapeHtml(phfaiValue)}</div>
        <div class="stat__n">${data.status === 'ok' ? '可計算' : '資料不足'}${data.low_coverage ? '・低覆蓋率' : ''}</div>
      </div>
    </div>

    <section class="card">
      <div class="card__title">資料覆蓋率</div>
      <table class="kv">
        <tr><th scope="row">可評估覆蓋率</th><td>${coverage === null ? '資料不足' : `${(coverage * 100).toFixed(1)} %`}（可評估餐點 / 已收錄餐點）</td></tr>
        <tr><th scope="row">完整覆蓋率（五維度皆完整）</th><td>0.0 %（GI 恆未知 → 全部餐點皆為降級評估）</td></tr>
        ${Object.keys(dimCoverage).map((key) => `<tr><th scope="row">${escapeHtml(dimLabels[key] || key)} 維度可用率</th><td>${dimCoverage[key] === null ? '資料不足' : `${(dimCoverage[key] * 100).toFixed(1)} %`}</td></tr>`).join('')}
      </table>
      <p class="note" style="margin: 8px 0 0">${escapeHtml(data.status_note || '')}</p>
    </section>

    <section class="card">
      <div class="card__title">五項取得缺口</div>
      ${GAP_ORDER.map((code) => (gaps[code] ? gapCard(gaps[code]) : '')).join('')}
      <div class="card__title" style="margin-top: 16px">硬限制／生活條件剔除統計</div>
      <table class="kv">
        ${Object.keys(data_excluded || {}).map((key) => `<tr><th scope="row">${escapeHtml(key)}</th><td>${escapeHtml(String(data_excluded[key] ?? 0))}</td></tr>`).join('')}
      </table>
    </section>

    <section class="card">
      <div class="card__title">模擬情境（合成模擬病歷）</div>
      <table class="kv">
        <tr><th scope="row">病歷</th><td>${escapeHtml(patient.patient_id)}｜${escapeHtml(patient.group || '')}｜年齡層 ${escapeHtml(patient.age_band || '')}</td></tr>
        <tr><th scope="row">說明</th><td>${escapeHtml(patient.synthetic_notice || '')}</td></tr>
        <tr><th scope="row">每餐醣類上限</th><td>${patient.carbs_limit_g_per_meal === null || patient.carbs_limit_g_per_meal === undefined ? '待確認（不套用篩選）' : `${patient.carbs_limit_g_per_meal} g/餐`}</td></tr>
        <tr><th scope="row">鈉上限</th><td>${patient.sodium_limit_mg === null || patient.sodium_limit_mg === undefined ? '待確認（不套用篩選）' : `${patient.sodium_limit_mg} mg/餐`}</td></tr>
        <tr><th scope="row">預算</th><td>${patient.budget_twd === null || patient.budget_twd === undefined ? '未設定' : `${patient.budget_twd} TWD（以 NTUFOOD 價位級距換算，非金額）`}</td></tr>
        <tr><th scope="row">步行距離上限</th><td>${patient.max_walk_m === null || patient.max_walk_m === undefined ? '未設定' : `${patient.max_walk_m} m`}</td></tr>
        <tr><th scope="row">過敏／禁忌</th><td>${(patient.allergies || []).length ? escapeHtml(patient.allergies.join('、')) : '未登錄（待確認）'}（硬限制先篩，不可被分數抵銷）</td></tr>
        <tr><th scope="row">起點</th><td>${escapeHtml(data.origin.name)}（${data.origin.lat}, ${data.origin.lng}）</td></tr>
        <tr><th scope="row">起點推導</th><td>${escapeHtml(data.origin.derivation || '')}</td></tr>
      </table>
      <p class="note" style="margin: 8px 0 0">${escapeHtml(data.disclaimer || '')}</p>
    </section>

    <section class="card">
      <div class="card__title">符合條件的餐點（型別推論・推估）</div>
      <table class="kv">
        <thead>
          <tr><th scope="col">菜名</th><th scope="col">型別</th><th scope="col">距離</th><th scope="col">燈號</th><th scope="col">加權分數</th></tr>
        </thead>
        <tbody>
          ${(data.recommendations || []).map((d) => `<tr>
            <th scope="row">${escapeHtml(d.meal_name_zh)}</th>
            <td>${escapeHtml(d.genre_zh)}</td>
            <td>${d.distance_m === null ? '資料不足' : `${d.distance_m} m`}</td>
            <td>${lightBadge(d.light)}</td>
            <td>${d.composite === null ? '資料不足' : d.composite}</td>
          </tr>`).join('')}
        </tbody>
      </table>
      <p class="note" style="margin: 8px 0 0">
        菜色為依店家名稱與型別推論之代表性餐點，非店家實際菜單；營養值為推估。
      </p>
    </section>

  </div>`;
}

import { CATEGORIES, SCENARIOS, SYNTHETIC_SAMPLE } from './scenarios.js';
import {
  buildTotpUri,
  generateTotp,
  randomSyntheticBase32,
  renderQrCanvas,
  renderQrDataUrl,
  renderQrSvg,
  verifyTotp,
} from './qr.js';

const $ = (id) => document.getElementById(id);

const state = {
  category: 'all',
  activeId: SCENARIOS[0].id,
  showAttrs: false,
  revealPasswords: true,
  statuses: new Map(),
  logs: [],
  cleanups: [],
  iframeEl: null,
};

function nowStamp() {
  const d = new Date();
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}:${String(d.getSeconds()).padStart(2, '0')}.${String(d.getMilliseconds()).padStart(3, '0')}`;
}

function activeScenario() {
  return SCENARIOS.find((s) => s.id === state.activeId) || SCENARIOS[0];
}

function visibleScenarios() {
  return state.category === 'all'
    ? SCENARIOS
    : SCENARIOS.filter((s) => s.category === state.category);
}

function registerCleanup(fn) {
  state.cleanups.push(fn);
}

function runCleanups() {
  while (state.cleanups.length > 0) {
    const fn = state.cleanups.pop();
    try { fn(); } catch { /* ignore */ }
  }
  state.iframeEl = null;
}

function addLog(type, detail, tone = 'info') {
  state.logs.unshift({
    time: nowStamp(),
    scenarioId: state.activeId,
    type,
    detail,
    tone,
  });
  if (state.logs.length > 120) state.logs.length = 120;
  renderLogs();
}

function renderLogs() {
  const wrap = $('logList');
  if (state.logs.length === 0) {
    wrap.innerHTML = '<div class="empty">尚无事件记录。聚焦或填充上方场景字段即可观测扩展行为。</div>';
    return;
  }
  wrap.innerHTML = '';
  for (const item of state.logs) {
    const row = document.createElement('div');
    row.className = 'log-row';
    const time = document.createElement('span');
    time.className = 'log-time';
    time.textContent = `[${item.time}] [${item.scenarioId}]`;
    const type = document.createElement('span');
    type.className = `log-type ${item.tone}`;
    type.textContent = item.type;
    const detail = document.createElement('span');
    detail.className = 'log-detail';
    detail.textContent = item.detail;
    row.append(time, type, detail);
    wrap.append(row);
  }
}

function setScenarioStatus(id, status) {
  state.statuses.set(id, status);
  renderScenarioList();
  renderDiagnostics();
}

function statusBadgeMeta(status) {
  switch (status) {
    case 'pass': return { text: 'PASS', cls: 'pass' };
    case 'filled': return { text: 'FILLED', cls: 'filled' };
    case 'fail': return { text: 'FAIL', cls: 'fail' };
    default: return { text: 'IDLE', cls: 'idle' };
  }
}

function formatInputValue(input) {
  const val = String(input.value || '');
  if (!val) return '(empty)';
  if (input.type === 'password' && !state.revealPasswords) {
    return `${'*'.repeat(Math.min(val.length, 12))} (len=${val.length})`;
  }
  return `${val} (len=${val.length})`;
}

function renderOriginBanner() {
  const banner = $('originBanner');
  const okHost = location.hostname === 'localhost' || location.protocol === 'https:';
  if (!okHost) {
    banner.classList.add('show');
    banner.innerHTML =
      '当前来源为 <code>' + location.origin + '</code>。请通过 <code>make serve-fixtures</code> 并访问 <code>http://localhost:8787/autofill/</code>，确保 Passkey Conditional UI 与扩展内容脚本权限完整生效。';
  } else {
    banner.classList.remove('show');
  }
}

function renderDiagnostics() {
  const scenario = activeScenario();
  const passCount = [...state.statuses.values()].filter((s) => s === 'pass' || s === 'filled').length;
  const items = [
    { label: 'location.origin', val: location.origin, cls: location.hostname === 'localhost' || location.protocol === 'https:' ? 'ok' : 'warn' },
    { label: 'isSecureContext', val: String(window.isSecureContext), cls: window.isSecureContext ? 'ok' : 'warn' },
    { label: 'activeScenario', val: `${scenario.id} (${scenario.kind})`, cls: '' },
    { label: 'expectedTrigger', val: `${scenario.expected.trigger} / ${scenario.expected.fieldSet ?? 'none'}`, cls: '' },
    { label: 'verifiedProgress', val: `${passCount} / ${SCENARIOS.length}`, cls: passCount > 0 ? 'ok' : '' },
  ];
  const strip = $('diagStrip');
  strip.innerHTML = '';
  for (const item of items) {
    const el = document.createElement('div');
    el.className = 'diag-item';
    const l = document.createElement('div');
    l.className = 'diag-label';
    l.textContent = item.label;
    const v = document.createElement('div');
    v.className = `diag-val ${item.cls}`;
    v.textContent = item.val;
    el.append(l, v);
    strip.append(el);
  }
}

function renderCategoryTabs() {
  const wrap = $('categoryTabs');
  wrap.innerHTML = '';
  for (const cat of CATEGORIES) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = `tab-btn${state.category === cat.id ? ' active' : ''}`;
    btn.textContent = `${cat.label} (${cat.count})`;
    btn.addEventListener('click', () => {
      state.category = cat.id;
      const list = visibleScenarios();
      if (!list.some((s) => s.id === state.activeId) && list.length > 0) {
        selectScenario(list[0].id);
      } else {
        renderCategoryTabs();
        renderScenarioList();
      }
    });
    wrap.append(btn);
  }
}

function renderScenarioList() {
  const wrap = $('scenarioList');
  wrap.innerHTML = '';
  for (const scenario of visibleScenarios()) {
    const item = document.createElement('button');
    item.type = 'button';
    item.className = `scenario-item${scenario.id === state.activeId ? ' active' : ''}`;
    const top = document.createElement('div');
    top.className = 'scenario-item-top';
    const title = document.createElement('span');
    title.className = 'scenario-item-title';
    const idBadge = document.createElement('span');
    idBadge.className = 'case-id';
    idBadge.textContent = scenario.id;
    const nameSpan = document.createElement('span');
    nameSpan.textContent = scenario.title;
    title.append(idBadge, nameSpan);

    const meta = statusBadgeMeta(state.statuses.get(scenario.id));
    const badge = document.createElement('span');
    badge.className = `badge ${meta.cls}`;
    badge.textContent = meta.text;
    top.append(title, badge);

    const sub = document.createElement('div');
    sub.className = 'scenario-item-meta';
    sub.textContent = `${scenario.expected.trigger} · ${scenario.expected.fieldSet ?? 'none'}`;
    item.append(top, sub);

    item.addEventListener('click', () => selectScenario(scenario.id));
    wrap.append(item);
  }
}

function applyFieldSpec(input, field) {
  input.type = field.type || 'text';
  if (field.name) input.name = field.name;
  if (field.id) input.id = field.id;
  if (field.autocomplete !== undefined) input.setAttribute('autocomplete', field.autocomplete);
  if (field.placeholder !== undefined) input.placeholder = field.placeholder;
  if (field.ariaLabel) input.setAttribute('aria-label', field.ariaLabel);
  if (field.inputMode) input.setAttribute('inputmode', field.inputMode);
  if (field.pattern) input.setAttribute('pattern', field.pattern);
  if (Number.isInteger(field.maxLength) && field.maxLength > 0) input.maxLength = field.maxLength;
  if (field.value !== undefined) input.value = field.value;
  if (field.disabled) input.disabled = true;
  if (field.readOnly) input.readOnly = true;
  if (field.hidden) input.hidden = true;
}

function evaluateAutoFilledStatus(scenario, container) {
  const inputs = [...container.querySelectorAll('input')].filter((el) => el.type !== 'checkbox' && !el.hidden);
  if (scenario.expected.trigger === 'none') return;
  if (scenario.expected.fieldSet === 'usernamePassword') {
    const user = inputs.find((el) => el.type !== 'password');
    const pass = inputs.find((el) => el.type === 'password');
    if (user?.value && pass?.value) setScenarioStatus(scenario.id, 'filled');
  } else if (scenario.id === 'C4') {
    const code = inputs.map((el) => el.value).join('');
    if (/^\d{6}$/.test(code)) setScenarioStatus(scenario.id, 'pass');
  } else if (inputs.some((el) => el.value)) {
    setScenarioStatus(scenario.id, 'filled');
  }
}

function wireFormTelemetry(owner, scenario, { onSubmit, onFieldEvent, extraTag = '' } = {}) {
  const prefix = extraTag ? `${extraTag} ` : '';
  for (const evtName of ['focusin', 'input', 'change']) {
    owner.addEventListener(evtName, (event) => {
      const target = event.target;
      if (!(target instanceof HTMLInputElement)) return;
      addLog(
        evtName,
        `${prefix}#${target.id || target.name || target.type} -> ${formatInputValue(target)} (bubbles=${event.bubbles}, composed=${event.composed}, trusted=${event.isTrusted})`,
      );
      if (evtName === 'input' || evtName === 'change') {
        evaluateAutoFilledStatus(scenario, owner);
        onFieldEvent?.(evtName, target, event);
        if (state.showAttrs) renderAttrInspector();
      }
    });
  }

  if (owner.tagName === 'FORM') {
    owner.addEventListener('submit', (event) => {
      event.preventDefault();
      const summary = [...owner.querySelectorAll('input')]
        .filter((el) => el.type !== 'checkbox' && !el.hidden)
        .map((el) => `${el.name || el.id}=${formatInputValue(el)}`)
        .join(', ');
      addLog('submit', `${prefix}${owner.id || 'form'}: ${summary}`, 'pass');
      onSubmit?.(owner, event);
    });
  }
}

function buildFormBox(formSpec, scenario, { onSubmit, onFieldEvent, extraTag = '' } = {}) {
  const box = document.createElement('div');
  box.className = 'form-box';

  const header = document.createElement('div');
  header.className = 'form-box-label';
  const labelSpan = document.createElement('span');
  labelSpan.textContent = formSpec.label || '';
  const expBadge = document.createElement('span');
  const hasExpect = Boolean(formSpec.expect?.fieldSet);
  expBadge.className = `badge ${hasExpect ? 'filled' : 'idle'}`;
  expBadge.textContent = hasExpect ? `expect: ${formSpec.expect.fieldSet}` : 'expect: none';
  header.append(labelSpan, expBadge);
  box.append(header);

  const owner = document.createElement(formSpec.ownerTag || 'form');
  for (const [k, v] of Object.entries(formSpec.ownerAttrs || {})) {
    if (v !== undefined && v !== null) owner.setAttribute(k, String(v));
  }

  if (formSpec.heading) {
    const h2 = document.createElement('h2');
    h2.textContent = formSpec.heading;
    owner.append(h2);
  }

  const otpCells = formSpec.fields.filter((f) => f.isOtpCell);
  const normalFields = formSpec.fields.filter((f) => !f.isOtpCell);

  if (otpCells.length > 0) {
    const row = document.createElement('div');
    row.className = 'otp-row';
    const cellInputs = [];
    for (const field of otpCells) {
      const input = document.createElement('input');
      input.className = 'otp-cell';
      applyFieldSpec(input, field);
      cellInputs.push(input);
      row.append(input);
    }
    cellInputs.forEach((cell, idx) => {
      cell.addEventListener('input', () => {
        if (cell.value.length === 1 && idx + 1 < cellInputs.length) {
          cellInputs[idx + 1].focus();
        }
      });
    });
    owner.append(row);
  }

  for (const field of normalFields) {
    if (field.type === 'checkbox') {
      const wrap = document.createElement('label');
      wrap.className = 'field-check';
      const input = document.createElement('input');
      applyFieldSpec(input, field);
      wrap.append(input, document.createTextNode(field.label || ''));
      owner.append(wrap);
      continue;
    }

    const fieldDiv = document.createElement('div');
    fieldDiv.className = 'field';
    if (field.hidden) fieldDiv.hidden = true;

    if (field.label) {
      const lbl = document.createElement('label');
      if (field.id) lbl.htmlFor = field.id;
      lbl.textContent = field.label;
      fieldDiv.append(lbl);
    }

    const input = document.createElement('input');
    applyFieldSpec(input, field);
    fieldDiv.append(input);

    if (field.inertParent) {
      const inertWrap = document.createElement('div');
      inertWrap.className = 'inert-box';
      inertWrap.setAttribute('inert', '');
      inertWrap.dataset.inertWrap = 'true';
      inertWrap.append(fieldDiv);
      owner.append(inertWrap);
    } else {
      owner.append(fieldDiv);
    }
  }

  if (formSpec.submitLabel) {
    const btn = document.createElement('button');
    btn.type = formSpec.ownerTag === 'form' ? 'submit' : 'button';
    btn.className = 'primary';
    btn.textContent = formSpec.submitLabel;
    if (formSpec.ownerTag !== 'form') {
      btn.addEventListener('click', () => {
        const summary = [...owner.querySelectorAll('input')]
          .filter((el) => el.type !== 'checkbox' && !el.hidden)
          .map((el) => `${el.name || el.id}=${formatInputValue(el)}`)
          .join(', ');
        addLog('submit', `${extraTag ? `${extraTag} ` : ''}${owner.id || 'role=form'}: ${summary}`, 'pass');
        onSubmit?.(owner);
      });
    }
    owner.append(btn);
  }

  if (Array.isArray(formSpec.secondaryLinks) && formSpec.secondaryLinks.length > 0) {
    const secRow = document.createElement('div');
    secRow.className = 'secondary-row';
    for (const linkText of formSpec.secondaryLinks) {
      // Omit explicit type="button" so content_dom.js button:not([type]) collects it into controlLabels.
      const secBtn = document.createElement('button');
      secBtn.textContent = linkText;
      secBtn.addEventListener('click', (event) => {
        event.preventDefault();
        addLog('secondary', `点击次级按钮「${linkText}」`);
      });
      secRow.append(secBtn);
    }
    owner.append(secRow);
  }

  wireFormTelemetry(owner, scenario, { onSubmit, onFieldEvent, extraTag });
  box.append(owner);
  return { box, owner };
}

function renderMultiStep(mount, scenario) {
  let stepIdx = 0;
  const captured = {};

  const bar = document.createElement('div');
  bar.className = 'step-bar';
  const body = document.createElement('div');
  mount.append(bar, body);

  function renderStep() {
    bar.innerHTML = '';
    scenario.steps.forEach((step, idx) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = `tab-btn${idx === stepIdx ? ' active' : ''}`;
      btn.textContent = step.label;
      btn.addEventListener('click', () => {
        stepIdx = idx;
        renderStep();
        if (state.showAttrs) renderAttrInspector();
      });
      bar.append(btn);
    });

    body.innerHTML = '';
    if (stepIdx >= scenario.steps.length) {
      const done = document.createElement('div');
      done.className = 'form-box';
      done.innerHTML = `<h2>三步登录流程完成</h2><p class="hint-text">已采集：username=${captured.username || '(empty)'}，password len=${(captured.password || '').length}，totp=${captured.totp || '(empty)'}</p>`;
      const restart = document.createElement('button');
      restart.type = 'button';
      restart.className = 'primary';
      restart.textContent = '重新开始三步流程';
      restart.addEventListener('click', () => {
        stepIdx = 0;
        renderStep();
      });
      done.append(restart);
      body.append(done);
      setScenarioStatus(scenario.id, 'pass');
      return;
    }

    const stepSpec = scenario.steps[stepIdx];
    const { box } = buildFormBox(stepSpec, scenario, {
      extraTag: `[Step ${stepIdx + 1}]`,
      onSubmit: (owner) => {
        for (const input of owner.querySelectorAll('input')) {
          if (input.name) captured[input.name] = input.value;
        }
        stepIdx += 1;
        renderStep();
        if (state.showAttrs) renderAttrInspector();
      },
    });
    body.append(box);
  }

  renderStep();
}

function renderShadowDom(mount, scenario) {
  let nested = false;
  const controls = document.createElement('div');
  controls.className = 'control-bar';
  const modeBtn = document.createElement('button');
  modeBtn.type = 'button';
  const hostWrap = document.createElement('div');
  controls.append(modeBtn);
  mount.append(controls, hostWrap);

  const shadowCss = `
    :host { display: block; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; color: inherit; }
    .form-box { padding: 16px; border-radius: 10px; border: 1px solid #94a3b855; background: rgba(148,163,184,0.08); max-width: 520px; }
    .form-box-label { font-size: 11.5px; font-family: ui-monospace, monospace; opacity: 0.72; margin-bottom: 8px; display: flex; justify-content: space-between; }
    h2 { margin: 0 0 12px; font-size: 16px; }
    .field { display: flex; flex-direction: column; gap: 4px; margin-bottom: 10px; }
    label { font-size: 12px; opacity: 0.8; }
    input { width: 100%; box-sizing: border-box; padding: 8px 10px; border-radius: 7px; border: 1px solid #94a3b866; background: Canvas; color: CanvasText; font-size: 13.5px; }
    button.primary { background: #2563eb; color: #fff; border: 1px solid #2563eb; padding: 7px 14px; border-radius: 7px; cursor: pointer; }
  `;

  function mountShadow() {
    modeBtn.textContent = nested ? '当前：2 层嵌套 ShadowRoot（点击切单层）' : '当前：1 层 ShadowRoot（点击切 2 层嵌套）';
    hostWrap.innerHTML = '';
    const outer = document.createElement('div');
    outer.id = 'd3-shadow-host-1';
    const root1 = outer.attachShadow({ mode: 'open' });
    let targetRoot = root1;
    if (nested) {
      const inner = document.createElement('div');
      inner.id = 'd3-shadow-host-2';
      root1.append(inner);
      targetRoot = inner.attachShadow({ mode: 'open' });
    }
    const style = document.createElement('style');
    style.textContent = shadowCss;
    const { box } = buildFormBox(scenario.forms[0], scenario, {
      extraTag: `[shadow depth=${nested ? 2 : 1}]`,
    });
    targetRoot.append(style, box);
    hostWrap.append(outer);
    addLog('shadow', `已挂载 ${nested ? 2 : 1} 层 Open ShadowRoot 登录表单`);
    if (state.showAttrs) renderAttrInspector();
  }

  modeBtn.addEventListener('click', () => {
    nested = !nested;
    mountShadow();
  });

  mountShadow();
}

function renderIframe(mount, scenario) {
  const controls = document.createElement('div');
  controls.className = 'control-bar';
  const resetBtn = document.createElement('button');
  resetBtn.type = 'button';
  resetBtn.textContent = '重置子帧表单';
  controls.append(resetBtn);

  const iframe = document.createElement('iframe');
  iframe.className = 'fixture-frame';
  iframe.src = './iframe.html';
  iframe.title = 'Keeva Autofill Same-Origin Iframe';
  state.iframeEl = iframe;

  resetBtn.addEventListener('click', () => {
    iframe.contentWindow?.postMessage({ type: 'keeva-autofill-iframe-cmd', cmd: 'reset' }, location.origin);
  });

  iframe.addEventListener('load', () => {
    iframe.contentWindow?.postMessage(
      { type: 'keeva-autofill-iframe-cmd', cmd: 'toggle-attrs', showAttrs: state.showAttrs },
      location.origin,
    );
  });

  const onMsg = (event) => {
    if (event.origin !== location.origin || event.data?.type !== 'keeva-autofill-iframe-event') return;
    const d = event.data;
    if (d.eventType === 'ready') {
      addLog('iframe', `子帧已加载 (topEqualSelf=${d.topEqualSelf})`);
    } else if (d.eventType === 'submit') {
      addLog('iframe:submit', `user=${d.username}, passwordLen=${d.passwordLen}`, 'pass');
      setScenarioStatus(scenario.id, 'pass');
    } else if (d.eventType === 'reset') {
      addLog('iframe:reset', '子帧表单已重置');
    } else {
      addLog(
        `iframe:${d.eventType}`,
        `#${d.fieldId} -> ${d.valueSummary} (bubbles=${d.bubbles}, composed=${d.composed}, trusted=${d.isTrusted})`,
      );
      if ((d.eventType === 'input' || d.eventType === 'change') && d.valueLength > 0) {
        setScenarioStatus(scenario.id, 'filled');
      }
    }
  };

  window.addEventListener('message', onMsg);
  registerCleanup(() => window.removeEventListener('message', onMsg));
  mount.append(controls, iframe);
}

function renderSpaMutation(mount, scenario) {
  const controls = document.createElement('div');
  controls.className = 'control-bar';
  const mountDelayedBtn = document.createElement('button');
  mountDelayedBtn.type = 'button';
  mountDelayedBtn.className = 'primary';
  mountDelayedBtn.textContent = '延迟 800ms 挂载表单';

  const swapBtn = document.createElement('button');
  swapBtn.type = 'button';
  swapBtn.textContent = '2 秒后替换表单 DOM（测试会话失效）';

  const toggleVisBtn = document.createElement('button');
  toggleVisBtn.type = 'button';
  toggleVisBtn.textContent = '切换 hidden 状态';

  const toggleInertBtn = document.createElement('button');
  toggleInertBtn.type = 'button';
  toggleInertBtn.textContent = '切换 inert 状态';

  const statusNote = document.createElement('div');
  statusNote.className = 'hint-text';
  statusNote.textContent = '当前未挂载表单，点击“延迟 800ms 挂载表单”测试 MutationObserver 唤醒。';

  const slot = document.createElement('div');
  let generation = 0;
  const timers = new Set();

  function trackTimer(id) {
    timers.add(id);
    return id;
  }

  registerCleanup(() => {
    for (const id of timers) clearTimeout(id);
    timers.clear();
  });

  function mountFreshForm(reason) {
    generation += 1;
    slot.innerHTML = '';
    slot.hidden = false;
    slot.removeAttribute('inert');
    const cloned = {
      ...scenario.forms[0],
      label: `${scenario.forms[0].label}（第 ${generation} 代 DOM）`,
    };
    const { box } = buildFormBox(cloned, scenario, { extraTag: `[gen=${generation}]` });
    slot.append(box);
    statusNote.textContent = `已挂载第 ${generation} 代表单（${reason}）。`;
    addLog('mutation', `挂载第 ${generation} 代 SPA 登录表单（${reason}）`, 'pass');
    if (state.showAttrs) renderAttrInspector();
  }

  mountDelayedBtn.addEventListener('click', () => {
    slot.innerHTML = '';
    statusNote.textContent = '等待 800ms 后挂载…';
    addLog('mutation', '清空表单，800ms 后延迟挂载');
    trackTimer(setTimeout(() => mountFreshForm('延迟 800ms'), 800));
  });

  swapBtn.addEventListener('click', () => {
    if (!slot.firstElementChild) mountFreshForm('替换前初始化');
    statusNote.textContent = '请立即打开 Keeva 下拉菜单，2 秒后将原地替换整个表单 DOM…';
    addLog('mutation', '倒计时 2 秒后原地替换表单 DOM', 'warn');
    trackTimer(setTimeout(() => mountFreshForm('原地替换 DOM'), 2000));
  });

  toggleVisBtn.addEventListener('click', () => {
    slot.hidden = !slot.hidden;
    statusNote.textContent = `容器 hidden=${slot.hidden}`;
    addLog('mutation', `切换容器 hidden=${slot.hidden}`);
  });

  toggleInertBtn.addEventListener('click', () => {
    const next = !slot.hasAttribute('inert');
    if (next) slot.setAttribute('inert', '');
    else slot.removeAttribute('inert');
    statusNote.textContent = `容器 inert=${next}`;
    addLog('mutation', `切换容器 inert=${next}`);
  });

  controls.append(mountDelayedBtn, swapBtn, toggleVisBtn, toggleInertBtn);
  mount.append(controls, statusNote, slot);
}

function renderControlledReact(mount, scenario) {
  const mirrorState = {
    username: '',
    password: '',
    inputEvents: 0,
    changeEvents: 0,
    sequence: [],
  };

  const mirror = document.createElement('div');
  mirror.className = 'mirror-box';

  function updateMirror() {
    const ok = Boolean(mirrorState.username && mirrorState.password && mirrorState.inputEvents >= 2 && mirrorState.changeEvents >= 2);
    mirror.innerHTML = `
      <div><strong>受控组件 State 镜像</strong> <span class="badge ${ok ? 'pass' : 'idle'}">${ok ? 'SYNCED' : 'WAITING'}</span></div>
      <div>state.username = ${JSON.stringify(mirrorState.username)}</div>
      <div>state.password = ${JSON.stringify(state.revealPasswords ? mirrorState.password : '*'.repeat(mirrorState.password.length))} (len=${mirrorState.password.length})</div>
      <div>events: input=${mirrorState.inputEvents}, change=${mirrorState.changeEvents}</div>
      <div>order: ${mirrorState.sequence.slice(-8).join(' -> ') || '(none)'}</div>
    `;
    if (ok) setScenarioStatus(scenario.id, 'pass');
  }

  const { box } = buildFormBox(scenario.forms[0], scenario, {
    extraTag: '[controlled]',
    onFieldEvent: (evtName, target, event) => {
      if (target.name === 'username') mirrorState.username = target.value;
      if (target.name === 'password') mirrorState.password = target.value;
      if (evtName === 'input') mirrorState.inputEvents += 1;
      if (evtName === 'change') mirrorState.changeEvents += 1;
      mirrorState.sequence.push(`${target.name}:${evtName}(b=${event.bubbles ? 1 : 0},c=${event.composed ? 1 : 0})`);
      updateMirror();
    },
  });

  updateMirror();
  mount.append(box, mirror);
}

function renderConditionalPasskey(mount, scenario) {
  let controller = null;
  const controls = document.createElement('div');
  controls.className = 'control-bar';

  const armBtn = document.createElement('button');
  armBtn.type = 'button';
  armBtn.className = 'primary';
  armBtn.textContent = '启动 Conditional Mediation 请求';

  const abortBtn = document.createElement('button');
  abortBtn.type = 'button';
  abortBtn.disabled = true;
  abortBtn.textContent = '中止请求 (Abort)';

  const link = document.createElement('a');
  link.className = 'nav-link';
  link.href = '../passkey/';
  link.textContent = '打开完整 24 项 Passkey 测试台 →';

  const statusLine = document.createElement('div');
  statusLine.className = 'hint-text';
  statusLine.textContent = '检测 PublicKeyCredential.isConditionalMediationAvailable 中…';

  if (typeof PublicKeyCredential?.isConditionalMediationAvailable === 'function') {
    PublicKeyCredential.isConditionalMediationAvailable()
      .then((avail) => {
        statusLine.textContent = `isConditionalMediationAvailable() = ${avail}。点击“启动 Conditional Mediation 请求”后聚焦下方账号框。`;
      })
      .catch(() => {
        statusLine.textContent = '无法查询 isConditionalMediationAvailable()。';
      });
  } else {
    statusLine.textContent = '当前浏览器上下文不支持 PublicKeyCredential.isConditionalMediationAvailable。';
  }

  function abortPending() {
    if (controller) {
      controller.abort();
      controller = null;
      armBtn.disabled = false;
      abortBtn.disabled = true;
    }
  }

  armBtn.addEventListener('click', async () => {
    abortPending();
    controller = new AbortController();
    armBtn.disabled = true;
    abortBtn.disabled = false;
    const challenge = new Uint8Array(32);
    crypto.getRandomValues(challenge);
    addLog('passkey', `发起 conditional mediation get (rpId=${location.hostname})`);
    statusLine.textContent = 'Conditional 请求挂起中：聚焦下方 Username / Passkey 输入框查看 Keeva 融合列表。';
    try {
      const cred = await navigator.credentials.get({
        mediation: 'conditional',
        signal: controller.signal,
        publicKey: {
          challenge,
          rpId: location.hostname,
          userVerification: 'preferred',
        },
      });
      addLog('passkey:ok', `收到通行密钥断言 id=${cred?.id || '(none)'}`, 'pass');
      statusLine.textContent = `Passkey 登录成功：id=${cred?.id || '(none)'}`;
      setScenarioStatus(scenario.id, 'pass');
    } catch (err) {
      addLog('passkey:err', `${err?.name || 'Error'}: ${err?.message || String(err)}`, err?.name === 'AbortError' ? 'warn' : 'fail');
      statusLine.textContent = `请求结束：${err?.name || 'Error'} (${err?.message || String(err)})`;
    } finally {
      controller = null;
      armBtn.disabled = false;
      abortBtn.disabled = true;
    }
  });

  abortBtn.addEventListener('click', () => {
    abortPending();
    addLog('passkey', '已主动中止 conditional 请求', 'warn');
  });

  registerCleanup(abortPending);
  controls.append(armBtn, abortBtn, link);
  const { box } = buildFormBox(scenario.forms[0], scenario);
  mount.append(controls, statusLine, box);
}

function renderQrElement(frame, uri, carrier) {
  frame.innerHTML = '';
  if (carrier === 'canvas') {
    const canvas = document.createElement('canvas');
    renderQrCanvas(canvas, uri, { sizePx: 220, quietModules: 4 });
    frame.append(canvas);
  } else if (carrier === 'img') {
    const img = document.createElement('img');
    img.alt = 'Synthetic TOTP QR';
    img.width = 220;
    img.height = 220;
    img.src = renderQrDataUrl(uri, { sizePx: 220, quietModules: 4 });
    frame.append(img);
  } else {
    frame.innerHTML = renderQrSvg(uri, { sizePx: 220, quietModules: 4 });
  }
}

function attachTotpLiveBox(metaCol, getSecret) {
  const liveBox = document.createElement('div');
  liveBox.className = 'totp-live';
  const codeSpan = document.createElement('span');
  codeSpan.className = 'totp-code';
  codeSpan.textContent = '------';
  const remainSpan = document.createElement('span');
  remainSpan.className = 'card-subtitle';
  const verifyBadge = document.createElement('span');
  verifyBadge.className = 'badge idle';
  verifyBadge.textContent = '等待回填';
  liveBox.append(document.createTextNode('预期实时口令'), codeSpan, remainSpan, verifyBadge);
  metaCol.append(liveBox);

  async function tick() {
    try {
      const { code, remainingSec } = await generateTotp(getSecret());
      codeSpan.textContent = `${code.slice(0, 3)} ${code.slice(3)}`;
      remainSpan.textContent = `剩余 ${remainingSec}s`;
    } catch {
      codeSpan.textContent = 'ERR';
    }
  }

  void tick();
  const timer = setInterval(() => { void tick(); }, 1000);
  registerCleanup(() => clearInterval(timer));
  return { verifyBadge, tick };
}

function renderQrTotp(mount, scenario) {
  let carrier = 'canvas';
  let secret = SYNTHETIC_SAMPLE.defaultTotpSecret;
  let account = SYNTHETIC_SAMPLE.username;

  const controls = document.createElement('div');
  controls.className = 'control-bar';
  const carrierBtns = {};
  for (const mode of ['canvas', 'img', 'svg']) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.textContent = `<${mode}> 载体`;
    btn.addEventListener('click', () => {
      carrier = mode;
      refresh();
      addLog('qr', `切换二维码渲染载体为 <${mode}>`);
    });
    carrierBtns[mode] = btn;
    controls.append(btn);
  }

  const randBtn = document.createElement('button');
  randBtn.type = 'button';
  randBtn.textContent = '随机合成密钥';
  randBtn.addEventListener('click', () => {
    secret = randomSyntheticBase32(20);
    account = `alice.${Math.floor(100 + Math.random() * 900)}@localhost`;
    refresh();
    addLog('qr', `已生成新合成 Base32 密钥（account=${account}）`);
  });
  controls.append(randBtn);

  const panel = document.createElement('div');
  panel.className = 'qr-panel';

  const qrCard = document.createElement('div');
  qrCard.className = 'qr-card';
  const qrFrame = document.createElement('div');
  qrFrame.className = 'qr-frame';
  const qrCaption = document.createElement('span');
  qrCaption.className = 'card-subtitle';
  qrCard.append(qrFrame, qrCaption);

  const metaCol = document.createElement('div');
  metaCol.className = 'qr-meta';
  const uriBox = document.createElement('div');
  uriBox.className = 'uri-box';
  metaCol.append(uriBox);

  const { verifyBadge, tick } = attachTotpLiveBox(metaCol, () => secret);

  const { box } = buildFormBox(scenario.forms[0], scenario, {
    extraTag: '[Q1]',
    onFieldEvent: async (_evt, target) => {
      const code = target.value.trim();
      if (!/^\d{6}$/.test(code)) {
        verifyBadge.className = 'badge idle';
        verifyBadge.textContent = '等待 6 位数字';
        return;
      }
      const res = await verifyTotp(secret, code);
      if (res.valid) {
        verifyBadge.className = 'badge pass';
        verifyBadge.textContent = `VERIFIED (step=${res.matchedOffset})`;
        addLog('totp:verify', `回填口令 ${code} 校验通过 (offset=${res.matchedOffset})`, 'pass');
        setScenarioStatus(scenario.id, 'pass');
      } else {
        verifyBadge.className = 'badge fail';
        verifyBadge.textContent = `MISMATCH (expect ${res.expectedCode})`;
        addLog('totp:verify', `口令 ${code} 不匹配当前预期 ${res.expectedCode}`, 'fail');
      }
    },
  });
  metaCol.append(box);
  panel.append(qrCard, metaCol);
  mount.append(controls, panel);

  function refresh() {
    for (const [mode, btn] of Object.entries(carrierBtns)) {
      btn.className = mode === carrier ? 'primary' : '';
    }
    const uri = buildTotpUri({ issuer: SYNTHETIC_SAMPLE.issuer, account, secret });
    renderQrElement(qrFrame, uri, carrier);
    qrCaption.textContent = `carrier: <${carrier}> · 220x220`;
    uriBox.textContent = uri;
    void tick();
  }

  refresh();
}

function renderQrDynamic(mount, scenario) {
  let secret = randomSyntheticBase32(20);
  let account = `dyn.${Math.floor(100 + Math.random() * 900)}@localhost`;
  let mounted = false;
  let timer = null;

  registerCleanup(() => {
    if (timer) clearTimeout(timer);
  });

  const controls = document.createElement('div');
  controls.className = 'control-bar';

  const delayBtn = document.createElement('button');
  delayBtn.type = 'button';
  delayBtn.className = 'primary';
  delayBtn.textContent = '延迟 600ms 挂载二维码';

  const rotateBtn = document.createElement('button');
  rotateBtn.type = 'button';
  rotateBtn.textContent = '轮换新合成密钥（改变 img src 签名）';

  controls.append(delayBtn, rotateBtn);

  const panel = document.createElement('div');
  panel.className = 'qr-panel';
  const qrCard = document.createElement('div');
  qrCard.className = 'qr-card';
  const qrFrame = document.createElement('div');
  qrFrame.className = 'qr-frame';
  qrFrame.innerHTML = '<span class="card-subtitle">尚未挂载二维码</span>';
  const qrCaption = document.createElement('span');
  qrCaption.className = 'card-subtitle';
  qrCaption.textContent = '等待延迟挂载';
  qrCard.append(qrFrame, qrCaption);

  const metaCol = document.createElement('div');
  metaCol.className = 'qr-meta';
  const uriBox = document.createElement('div');
  uriBox.className = 'uri-box';
  uriBox.textContent = '点击“延迟 600ms 挂载二维码”开始测试 MutationObserver 探测。';
  metaCol.append(uriBox);

  const { verifyBadge, tick } = attachTotpLiveBox(metaCol, () => secret);

  const { box } = buildFormBox(scenario.forms[0], scenario, {
    extraTag: '[Q2]',
    onFieldEvent: async (_evt, target) => {
      const code = target.value.trim();
      if (!/^\d{6}$/.test(code)) return;
      const res = await verifyTotp(secret, code);
      verifyBadge.className = `badge ${res.valid ? 'pass' : 'fail'}`;
      verifyBadge.textContent = res.valid ? `VERIFIED (step=${res.matchedOffset})` : `MISMATCH (${res.expectedCode})`;
      addLog('totp:verify', res.valid ? `动态 QR 口令 ${code} 校验通过` : `口令 ${code} 不匹配`, res.valid ? 'pass' : 'fail');
      if (res.valid) setScenarioStatus(scenario.id, 'pass');
    },
  });
  metaCol.append(box);
  panel.append(qrCard, metaCol);
  mount.append(controls, panel);

  function paintImg() {
    mounted = true;
    const uri = buildTotpUri({ issuer: SYNTHETIC_SAMPLE.issuer, account, secret });
    renderQrElement(qrFrame, uri, 'img');
    qrCaption.textContent = `<img> dataURL · ${account}`;
    uriBox.textContent = uri;
    void tick();
  }

  delayBtn.addEventListener('click', () => {
    if (timer) clearTimeout(timer);
    qrFrame.innerHTML = '<span class="card-subtitle">600ms 后挂载…</span>';
    addLog('qr', '600ms 后动态插入 TOTP 二维码');
    timer = setTimeout(() => {
      paintImg();
      addLog('qr', '动态 TOTP 二维码已插入 DOM', 'pass');
    }, 600);
  });

  rotateBtn.addEventListener('click', () => {
    secret = randomSyntheticBase32(20);
    account = `dyn.${Math.floor(100 + Math.random() * 900)}@localhost`;
    if (!mounted) {
      paintImg();
    } else {
      const img = qrFrame.querySelector('img');
      const uri = buildTotpUri({ issuer: SYNTHETIC_SAMPLE.issuer, account, secret });
      if (img) img.src = renderQrDataUrl(uri, { sizePx: 220, quietModules: 4 });
      qrCaption.textContent = `<img> rotated · ${account}`;
      uriBox.textContent = uri;
      void tick();
    }
    addLog('qr', `已轮换密钥并更新 img.src（account=${account}）`, 'warn');
  });
}

function renderQrNegative(mount) {
  let showReal = false;
  const controls = document.createElement('div');
  controls.className = 'control-bar';
  const toggleBtn = document.createElement('button');
  toggleBtn.type = 'button';
  toggleBtn.textContent = '附加真 TOTP 二维码（验证跳过干扰项）';
  controls.append(toggleBtn);

  const panel = document.createElement('div');
  panel.className = 'qr-panel';

  const decoyCard = document.createElement('div');
  decoyCard.className = 'qr-card';
  const decoyFrame = document.createElement('div');
  decoyFrame.className = 'qr-frame';
  const decoyUrl = 'https://localhost:8787/autofill/';
  renderQrElement(decoyFrame, decoyUrl, 'canvas');
  const decoyCap = document.createElement('span');
  decoyCap.className = 'card-subtitle';
  decoyCap.textContent = '非 TOTP 二维码（预期无徽章）';
  decoyCard.append(decoyFrame, decoyCap);

  const realSlot = document.createElement('div');
  panel.append(decoyCard, realSlot);
  mount.append(controls, panel);

  toggleBtn.addEventListener('click', () => {
    showReal = !showReal;
    toggleBtn.textContent = showReal ? '移除真 TOTP 二维码' : '附加真 TOTP 二维码（验证跳过干扰项）';
    realSlot.innerHTML = '';
    if (showReal) {
      const realCard = document.createElement('div');
      realCard.className = 'qr-card';
      const realFrame = document.createElement('div');
      realFrame.className = 'qr-frame';
      const uri = buildTotpUri({
        issuer: SYNTHETIC_SAMPLE.issuer,
        account: 'decoy.mix@localhost',
        secret: SYNTHETIC_SAMPLE.defaultTotpSecret,
      });
      renderQrElement(realFrame, uri, 'canvas');
      const realCap = document.createElement('span');
      realCap.className = 'card-subtitle';
      realCap.textContent = '真 TOTP 二维码（仅此处应出现徽章）';
      realCard.append(realFrame, realCap);
      realSlot.append(realCard);
      addLog('qr', '已附加真 TOTP 二维码到非 TOTP 二维码之后');
    } else {
      addLog('qr', '已移除真 TOTP 二维码，仅保留非 TOTP 干扰码');
    }
  });
}

function collectStageInputs() {
  const found = [];
  const visit = (root, prefix = '') => {
    for (const el of root.querySelectorAll('input')) {
      found.push({ el, scope: prefix || 'document' });
    }
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT);
    let node = walker.nextNode();
    while (node) {
      if (node.shadowRoot) {
        visit(node.shadowRoot, prefix ? `${prefix} > shadow` : 'shadow');
      }
      node = walker.nextNode();
    }
  };
  visit($('stageMount'));
  return found;
}

function renderAttrInspector() {
  const wrap = $('attrInspector');
  wrap.hidden = !state.showAttrs;
  if (!state.showAttrs) return;

  const entries = collectStageInputs();
  if (entries.length === 0) {
    wrap.innerHTML = '<div class="empty">当前主文档舞台无 input 元素（如在 iframe 或尚未挂载的 SPA 场景）。</div>';
    return;
  }

  const rows = entries
    .map(({ el, scope }) => {
      const flags = [
        el.disabled ? 'disabled' : '',
        el.readOnly ? 'readonly' : '',
        el.hidden ? 'hidden' : '',
        el.closest('[inert]') ? 'inert' : '',
      ].filter(Boolean).join(', ') || 'editable';
      return `<tr>
        <td>${scope}</td>
        <td>#${el.id || '-'} / ${el.name || '-'}</td>
        <td>${el.type}</td>
        <td>${el.getAttribute('autocomplete') ?? ''}</td>
        <td>${el.getAttribute('inputmode') ?? ''}</td>
        <td>${el.getAttribute('pattern') ?? ''}</td>
        <td>${el.maxLength > 0 ? el.maxLength : ''}</td>
        <td>${flags}</td>
      </tr>`;
    })
    .join('');

  wrap.innerHTML = `
    <table>
      <thead>
        <tr>
          <th>scope</th>
          <th>id / name</th>
          <th>type</th>
          <th>autocomplete</th>
          <th>inputmode</th>
          <th>pattern</th>
          <th>maxlength</th>
          <th>state</th>
        </tr>
      </thead>
      <tbody>${rows}</tbody>
    </table>
  `;
}

const PASSKEY_STORE_KEY = 'keeva_autofill_lab_passkeys_v1';

function pkB64UrlEncode(input) {
  const bytes = input instanceof Uint8Array
    ? input
    : ArrayBuffer.isView(input)
      ? new Uint8Array(input.buffer, input.byteOffset, input.byteLength)
      : new Uint8Array(input);
  let bin = '';
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function pkB64UrlDecode(str) {
  let b64 = String(str || '').replace(/-/g, '+').replace(/_/g, '/');
  while (b64.length % 4) b64 += '=';
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

function pkRandomBytes(len) {
  const out = new Uint8Array(len);
  crypto.getRandomValues(out);
  return out;
}

function loadLocalPasskeys() {
  try {
    const parsed = JSON.parse(localStorage.getItem(PASSKEY_STORE_KEY) || '[]');
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

function saveLocalPasskeys(items) {
  localStorage.setItem(PASSKEY_STORE_KEY, JSON.stringify(items));
}

function verifyClientData(clientDataJSON, expectedType, expectedChallenge) {
  const text = new TextDecoder().decode(clientDataJSON);
  const parsed = JSON.parse(text);
  const expectedB64 = pkB64UrlEncode(expectedChallenge);
  const checks = {
    typeOk: parsed.type === expectedType,
    originOk: parsed.origin === location.origin,
    challengeOk: parsed.challenge === expectedB64,
  };
  return {
    ok: checks.typeOk && checks.originOk && checks.challengeOk,
    parsed,
    checks,
  };
}

function renderPasskeyCreate(mount, scenario) {
  let controller = null;
  const rand = Math.floor(100 + Math.random() * 900);

  const box = document.createElement('div');
  box.className = 'form-box';
  box.innerHTML = `
    <div class="form-box-label"><span>navigator.credentials.create</span><span class="badge filled">rpId: ${location.hostname}</span></div>
    <h2>注册新 Passkey（合成账号）</h2>
    <div class="field">
      <label for="p1-user-name">user.name</label>
      <input id="p1-user-name" type="text" value="passkey.${rand}@localhost" />
    </div>
    <div class="field">
      <label for="p1-display-name">user.displayName</label>
      <input id="p1-display-name" type="text" value="Passkey Demo ${rand}" />
    </div>
  `;

  const controls = document.createElement('div');
  controls.className = 'control-bar';
  const createBtn = document.createElement('button');
  createBtn.type = 'button';
  createBtn.className = 'primary';
  createBtn.textContent = '创建 Passkey (create)';

  const randBtn = document.createElement('button');
  randBtn.type = 'button';
  randBtn.textContent = '随机合成账号';

  const abortBtn = document.createElement('button');
  abortBtn.type = 'button';
  abortBtn.disabled = true;
  abortBtn.textContent = '中止 (Abort)';

  const resultBox = document.createElement('div');
  resultBox.className = 'mirror-box';
  resultBox.textContent = '等待发起 Passkey 注册…';

  function abortPending() {
    if (controller) {
      controller.abort();
      controller = null;
      createBtn.disabled = false;
      abortBtn.disabled = true;
    }
  }
  registerCleanup(abortPending);

  randBtn.addEventListener('click', () => {
    const n = Math.floor(100 + Math.random() * 900);
    box.querySelector('#p1-user-name').value = `passkey.${n}@localhost`;
    box.querySelector('#p1-display-name').value = `Passkey Demo ${n}`;
  });

  abortBtn.addEventListener('click', () => {
    abortPending();
    addLog('passkey', '已中止 Passkey 注册请求', 'warn');
  });

  createBtn.addEventListener('click', async () => {
    abortPending();
    controller = new AbortController();
    createBtn.disabled = true;
    abortBtn.disabled = false;
    const challenge = pkRandomBytes(32);
    const userId = pkRandomBytes(16);
    const userName = box.querySelector('#p1-user-name').value.trim() || `passkey.${rand}@localhost`;
    const displayName = box.querySelector('#p1-display-name').value.trim() || userName;
    addLog('passkey:create', `发起注册 rpId=${location.hostname}, user=${userName}`);
    resultBox.textContent = '等待 Keeva 主窗口确认创建通行密钥…';
    try {
      const cred = await navigator.credentials.create({
        signal: controller.signal,
        publicKey: {
          challenge,
          rp: { name: 'Keeva Extension Lab', id: location.hostname },
          user: { id: userId, name: userName, displayName },
          pubKeyCredParams: [
            { type: 'public-key', alg: -7 },
            { type: 'public-key', alg: -257 },
          ],
          authenticatorSelection: {
            residentKey: 'required',
            userVerification: 'preferred',
          },
          attestation: 'none',
          timeout: 60000,
        },
      });
      const verified = verifyClientData(cred.response.clientDataJSON, 'webauthn.create', challenge);
      const list = loadLocalPasskeys();
      list.unshift({
        id: cred.id,
        rawId: pkB64UrlEncode(cred.rawId),
        rpId: location.hostname,
        userName,
        displayName,
        createdAt: new Date().toISOString(),
      });
      saveLocalPasskeys(list.slice(0, 20));
      resultBox.innerHTML = `
        <div><strong>注册完成</strong> <span class="badge ${verified.ok ? 'pass' : 'fail'}">${verified.ok ? 'VERIFIED' : 'CHECK FAIL'}</span></div>
        <div>credential.id = ${cred.id}</div>
        <div>user = ${userName}</div>
        <div>clientData = type:${verified.checks.typeOk}, origin:${verified.checks.originOk}, challenge:${verified.checks.challengeOk}</div>
      `;
      addLog('passkey:create:ok', `创建成功 id=${cred.id} (verified=${verified.ok})`, verified.ok ? 'pass' : 'fail');
      if (verified.ok) setScenarioStatus(scenario.id, 'pass');
    } catch (err) {
      resultBox.textContent = `注册失败：${err?.name || 'Error'} — ${err?.message || String(err)}`;
      addLog('passkey:create:err', `${err?.name || 'Error'}: ${err?.message || String(err)}`, 'fail');
    } finally {
      controller = null;
      createBtn.disabled = false;
      abortBtn.disabled = true;
    }
  });

  controls.append(createBtn, randBtn, abortBtn);
  box.append(controls);
  mount.append(box, resultBox);
}

function renderPasskeyGet(mount, scenario) {
  let controller = null;
  const controls = document.createElement('div');
  controls.className = 'control-bar';

  const getBtn = document.createElement('button');
  getBtn.type = 'button';
  getBtn.className = 'primary';
  getBtn.textContent = '发现式 Passkey 登录 (get)';

  const abortBtn = document.createElement('button');
  abortBtn.type = 'button';
  abortBtn.disabled = true;
  abortBtn.textContent = '中止 (Abort)';

  const resultBox = document.createElement('div');
  resultBox.className = 'mirror-box';
  resultBox.textContent = '点击上方按钮发起 discoverable credentials.get（测试库已预置 alice.demo@localhost 通行密钥）。';

  function abortPending() {
    if (controller) {
      controller.abort();
      controller = null;
      getBtn.disabled = false;
      abortBtn.disabled = true;
    }
  }
  registerCleanup(abortPending);

  abortBtn.addEventListener('click', () => {
    abortPending();
    addLog('passkey', '已中止 Passkey 登录请求', 'warn');
  });

  getBtn.addEventListener('click', async () => {
    abortPending();
    controller = new AbortController();
    getBtn.disabled = true;
    abortBtn.disabled = false;
    const challenge = pkRandomBytes(32);
    addLog('passkey:get', `发起发现式登录 rpId=${location.hostname}`);
    resultBox.textContent = '等待 Keeva 通行密钥选择器确认…';
    try {
      const cred = await navigator.credentials.get({
        signal: controller.signal,
        publicKey: {
          challenge,
          rpId: location.hostname,
          userVerification: 'preferred',
          timeout: 60000,
        },
      });
      const verified = verifyClientData(cred.response.clientDataJSON, 'webauthn.get', challenge);
      const userHandle = cred.response.userHandle ? pkB64UrlEncode(cred.response.userHandle) : '(none)';
      const sigLen = cred.response.signature ? cred.response.signature.byteLength : 0;
      resultBox.innerHTML = `
        <div><strong>登录断言验证</strong> <span class="badge ${verified.ok ? 'pass' : 'fail'}">${verified.ok ? 'VERIFIED' : 'CHECK FAIL'}</span></div>
        <div>credential.id = ${cred.id}</div>
        <div>userHandle = ${userHandle}</div>
        <div>signatureBytes = ${sigLen}</div>
        <div>clientData = type:${verified.checks.typeOk}, origin:${verified.checks.originOk}, challenge:${verified.checks.challengeOk}</div>
      `;
      addLog('passkey:get:ok', `断言成功 id=${cred.id}, sig=${sigLen}B (verified=${verified.ok})`, verified.ok ? 'pass' : 'fail');
      if (verified.ok) setScenarioStatus(scenario.id, 'pass');
    } catch (err) {
      resultBox.textContent = `登录失败：${err?.name || 'Error'} — ${err?.message || String(err)}`;
      addLog('passkey:get:err', `${err?.name || 'Error'}: ${err?.message || String(err)}`, 'fail');
    } finally {
      controller = null;
      getBtn.disabled = false;
      abortBtn.disabled = true;
    }
  });

  controls.append(getBtn, abortBtn);
  mount.append(controls, resultBox);
}

function renderPasskeyAllowExclude(mount, scenario) {
  const creds = loadLocalPasskeys().filter((c) => c.rpId === location.hostname);
  const controls = document.createElement('div');
  controls.className = 'control-bar';

  const allowBtn = document.createElement('button');
  allowBtn.type = 'button';
  allowBtn.className = 'primary';
  allowBtn.textContent = '使用最近 P1 凭证登录 (allowCredentials)';
  allowBtn.disabled = creds.length === 0;

  const excludeBtn = document.createElement('button');
  excludeBtn.type = 'button';
  excludeBtn.textContent = '测试 excludeCredentials 防重注册 (期望 InvalidStateError)';
  excludeBtn.disabled = creds.length === 0;

  const unknownBtn = document.createElement('button');
  unknownBtn.type = 'button';
  unknownBtn.textContent = '测试未知 allowCredentials（应回退原生）';

  const resultBox = document.createElement('div');
  resultBox.className = 'mirror-box';
  resultBox.textContent = creds.length > 0
    ? `当前本地已记录 ${creds.length} 条本机凭证，最新：${creds[0].userName} (${creds[0].id.slice(0, 16)}…)`
    : '提示：先在 P1 注册一条凭证后可测 allowCredentials / excludeCredentials；也可直接点右侧测未知凭证回退。';

  allowBtn.addEventListener('click', async () => {
    const latest = loadLocalPasskeys().find((c) => c.rpId === location.hostname);
    if (!latest) return;
    const challenge = pkRandomBytes(32);
    addLog('passkey:allow', `指定凭证登录 id=${latest.id}`);
    try {
      const cred = await navigator.credentials.get({
        publicKey: {
          challenge,
          rpId: location.hostname,
          allowCredentials: [{ type: 'public-key', id: pkB64UrlDecode(latest.rawId) }],
          userVerification: 'preferred',
          timeout: 60000,
        },
      });
      const ok = cred.id === latest.id && verifyClientData(cred.response.clientDataJSON, 'webauthn.get', challenge).ok;
      resultBox.textContent = `指定登录结果：${ok ? 'PASS' : 'MISMATCH'} (id=${cred.id})`;
      addLog('passkey:allow:ok', `指定凭证登录成功 id=${cred.id}`, ok ? 'pass' : 'fail');
      if (ok) setScenarioStatus(scenario.id, 'pass');
    } catch (err) {
      resultBox.textContent = `指定登录异常：${err?.name}: ${err?.message || String(err)}`;
      addLog('passkey:allow:err', `${err?.name}: ${err?.message || String(err)}`, 'fail');
    }
  });

  excludeBtn.addEventListener('click', async () => {
    const latest = loadLocalPasskeys().find((c) => c.rpId === location.hostname);
    if (!latest) return;
    addLog('passkey:exclude', `携带 excludeCredentials=[${latest.id}] 发起注册`);
    try {
      await navigator.credentials.create({
        publicKey: {
          challenge: pkRandomBytes(32),
          rp: { name: 'Keeva Extension Lab', id: location.hostname },
          user: { id: pkRandomBytes(16), name: latest.userName, displayName: latest.displayName },
          pubKeyCredParams: [{ type: 'public-key', alg: -7 }],
          excludeCredentials: [{ type: 'public-key', id: pkB64UrlDecode(latest.rawId) }],
          timeout: 30000,
        },
      });
      resultBox.textContent = 'FAIL：未拦截重复注册';
      addLog('passkey:exclude:fail', '预期 InvalidStateError，但注册竟成功返回', 'fail');
    } catch (err) {
      const hit = err?.name === 'InvalidStateError';
      resultBox.textContent = `${hit ? 'PASS（命中预期 InvalidStateError）' : '收到异常'}：${err?.name}: ${err?.message || String(err)}`;
      addLog('passkey:exclude', `${err?.name}: ${err?.message || String(err)}`, hit ? 'pass' : 'warn');
      if (hit) setScenarioStatus(scenario.id, 'pass');
    }
  });

  unknownBtn.addEventListener('click', async () => {
    addLog('passkey:unknown', '携带随机未知 credentialId 发起登录（预期回退原生）');
    try {
      const cred = await navigator.credentials.get({
        publicKey: {
          challenge: pkRandomBytes(32),
          rpId: location.hostname,
          allowCredentials: [{ type: 'public-key', id: pkRandomBytes(32) }],
          timeout: 15000,
        },
      });
      resultBox.textContent = `收到凭证 id=${cred?.id}`;
    } catch (err) {
      resultBox.textContent = `回退原生返回：${err?.name}: ${err?.message || String(err)}`;
      addLog('passkey:unknown', `回退原生结束：${err?.name}`, 'warn');
    }
  });

  controls.append(allowBtn, excludeBtn, unknownBtn);
  mount.append(controls, resultBox);
}

function renderPasskeyEdge(mount, scenario) {
  const controls = document.createElement('div');
  controls.className = 'control-bar';

  const crossBtn = document.createElement('button');
  crossBtn.type = 'button';
  crossBtn.textContent = 'cross-platform 安全密钥（回退原生）';

  const edBtn = document.createElement('button');
  edBtn.type = 'button';
  edBtn.textContent = '仅 Ed25519 (-8)（回退原生）';

  const abortBtn = document.createElement('button');
  abortBtn.type = 'button';
  abortBtn.className = 'primary';
  abortBtn.textContent = '500ms 自动 Abort（期望 AbortError）';

  const iframeBtn = document.createElement('button');
  iframeBtn.type = 'button';
  iframeBtn.textContent = '同源 Iframe 内调用 credentials.get';

  const resultBox = document.createElement('div');
  resultBox.className = 'mirror-box';
  resultBox.textContent = '选择上方任意边界项执行测试。完整 24 项协议深测见顶部“Passkey 协议深测 (24 项)”。';

  crossBtn.addEventListener('click', async () => {
    addLog('passkey:edge', '发起 cross-platform create（预期回退原生）');
    try {
      await navigator.credentials.create({
        publicKey: {
          challenge: pkRandomBytes(32),
          rp: { name: 'Keeva Lab', id: location.hostname },
          user: { id: pkRandomBytes(16), name: 'roaming@localhost', displayName: 'Roaming Key' },
          pubKeyCredParams: [{ type: 'public-key', alg: -7 }],
          authenticatorSelection: { authenticatorAttachment: 'cross-platform' },
          timeout: 15000,
        },
      });
    } catch (err) {
      resultBox.textContent = `cross-platform 回退结果：${err?.name}: ${err?.message || String(err)}`;
      addLog('passkey:edge', `cross-platform -> ${err?.name}`, 'warn');
    }
  });

  edBtn.addEventListener('click', async () => {
    addLog('passkey:edge', '发起仅 Ed25519 (-8) create（预期回退原生）');
    try {
      await navigator.credentials.create({
        publicKey: {
          challenge: pkRandomBytes(32),
          rp: { name: 'Keeva Lab', id: location.hostname },
          user: { id: pkRandomBytes(16), name: 'ed25519@localhost', displayName: 'Ed25519 Only' },
          pubKeyCredParams: [{ type: 'public-key', alg: -8 }],
          timeout: 15000,
        },
      });
    } catch (err) {
      resultBox.textContent = `Ed25519 回退结果：${err?.name}: ${err?.message || String(err)}`;
      addLog('passkey:edge', `Ed25519 -> ${err?.name}`, 'warn');
    }
  });

  abortBtn.addEventListener('click', async () => {
    const ac = new AbortController();
    setTimeout(() => ac.abort(), 500);
    addLog('passkey:edge', '发起 500ms 后自动 Abort 的 credentials.get');
    try {
      await navigator.credentials.get({
        signal: ac.signal,
        publicKey: { challenge: pkRandomBytes(32), rpId: location.hostname, timeout: 15000 },
      });
      resultBox.textContent = 'FAIL：未按预期中止';
    } catch (err) {
      const hit = err?.name === 'AbortError';
      resultBox.textContent = `${hit ? 'PASS（命中 AbortError）' : '异常'}：${err?.name}: ${err?.message || String(err)}`;
      addLog('passkey:edge', `Abort 测试 -> ${err?.name}`, hit ? 'pass' : 'fail');
      if (hit) setScenarioStatus(scenario.id, 'pass');
    }
  });

  iframeBtn.addEventListener('click', () => {
    const token = pkB64UrlEncode(pkRandomBytes(8));
    const frame = document.createElement('iframe');
    frame.style.display = 'none';
    frame.src = `../passkey/iframe.html?token=${encodeURIComponent(token)}`;
    const onMsg = (ev) => {
      if (ev.origin !== location.origin || ev.data?.type !== 'keeva-iframe-passkey-result' || ev.data.token !== token) return;
      window.removeEventListener('message', onMsg);
      frame.remove();
      resultBox.textContent = `同源 Iframe 结果：ok=${ev.data.ok}, error=${ev.data.errorName || 'none'}, topEqualSelf=${ev.data.topEqualSelf}`;
      addLog('passkey:iframe', resultBox.textContent, ev.data.ok ? 'pass' : 'warn');
    };
    window.addEventListener('message', onMsg);
    registerCleanup(() => {
      window.removeEventListener('message', onMsg);
      frame.remove();
    });
    document.body.append(frame);
    resultBox.textContent = '已在隐藏同源 iframe 中调用 credentials.get…';
  });

  controls.append(crossBtn, edBtn, abortBtn, iframeBtn);
  mount.append(controls, resultBox);
}

const U4_SESSION_KEY = 'keeva_autofill_lab_u4_flow_v1';

function loadU4FlowState() {
  try {
    const raw = sessionStorage.getItem(U4_SESSION_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === 'object' ? parsed : null;
  } catch {
    return null;
  }
}

function saveU4FlowState(flow) {
  try {
    // Store only non-secret flow state and synthetic username; never persist passwords.
    sessionStorage.setItem(
      U4_SESSION_KEY,
      JSON.stringify({
        stepIdx: flow.stepIdx,
        username: flow.username,
        jsButtonMode: flow.jsButtonMode,
        includeHiddenUser: flow.includeHiddenUser,
        fullPageNav: flow.fullPageNav,
        pwLen: flow.pwLen,
      }),
    );
  } catch { /* ignore */ }
}

function clearU4FlowState() {
  try {
    sessionStorage.removeItem(U4_SESSION_KEY);
  } catch { /* ignore */ }
}

function renderCaptureMultiStep(mount, scenario) {
  const saved = loadU4FlowState();
  const flow = {
    stepIdx: Number.isInteger(saved?.stepIdx) && saved.stepIdx >= 0 && saved.stepIdx <= scenario.steps.length
      ? saved.stepIdx
      : 0,
    username: typeof saved?.username === 'string' ? saved.username : '',
    jsButtonMode: typeof saved?.jsButtonMode === 'boolean' ? saved.jsButtonMode : true,
    includeHiddenUser: typeof saved?.includeHiddenUser === 'boolean' ? saved.includeHiddenUser : true,
    fullPageNav: typeof saved?.fullPageNav === 'boolean' ? saved.fullPageNav : false,
    pwLen: Number.isInteger(saved?.pwLen) && saved.pwLen >= 0 ? saved.pwLen : 0,
  };
  let presetPair = null;

  const controls = document.createElement('div');
  controls.className = 'control-bar';

  const presetBtn = document.createElement('button');
  presetBtn.type = 'button';
  presetBtn.className = 'primary';
  presetBtn.textContent = '填入当前步合成新账号';

  const makeToggle = (labelText, checked, onChange) => {
    const wrap = document.createElement('label');
    wrap.className = 'field-check';
    wrap.style.margin = '0';
    wrap.style.fontSize = '12px';
    const input = document.createElement('input');
    input.type = 'checkbox';
    input.checked = checked;
    input.addEventListener('change', () => onChange(Boolean(input.checked)));
    wrap.append(input, document.createTextNode(labelText));
    return wrap;
  };

  const jsToggle = makeToggle(
    'Google 风格 JS 按钮（<button type="button">，不触发原生 submit）',
    flow.jsButtonMode,
    (val) => {
      flow.jsButtonMode = val;
      if (flow.fullPageNav) saveU4FlowState(flow);
      addLog('mode', `U4 提交模式切换为 ${val ? 'JS button[type="button"]' : '原生 form submit'}`);
      renderStep();
    },
  );
  const hiddenToggle = makeToggle(
    '密码页附带隐藏用户名框（Google 风格 hidden email）',
    flow.includeHiddenUser,
    (val) => {
      flow.includeHiddenUser = val;
      if (flow.fullPageNav) saveU4FlowState(flow);
      addLog('mode', `U4 Step 3 隐藏用户名框：${val ? '开启' : '移除'}`);
      renderStep();
    },
  );
  const navToggle = makeToggle(
    '真实同源整页跳转（跨 documentId / pagehide）',
    flow.fullPageNav,
    (val) => {
      flow.fullPageNav = val;
      if (val) saveU4FlowState(flow);
      else clearU4FlowState();
      addLog('mode', `U4 跳转模式切换为 ${val ? '真实同源整页跳转' : 'SPA 原地切换 DOM'}`);
    },
  );

  controls.append(presetBtn);
  const toggles = document.createElement('div');
  toggles.className = 'control-bar';
  toggles.append(jsToggle, hiddenToggle, navToggle);

  const bar = document.createElement('div');
  bar.className = 'step-bar';
  const body = document.createElement('div');
  let activeOwner = null;

  function ensurePresetPair() {
    if (!presetPair) {
      const rand = Math.floor(100 + Math.random() * 900);
      presetPair = {
        username: flow.username || `step.${rand}@localhost`,
        password: `StepDemo!${rand}`,
      };
    }
    return presetPair;
  }

  function setInputValue(el, value) {
    el.value = value;
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }

  presetBtn.addEventListener('click', () => {
    if (!activeOwner) return;
    const pair = ensurePresetPair();
    if (flow.stepIdx === 0) {
      const idInput = activeOwner.querySelector('#u4-identifier');
      if (idInput) setInputValue(idInput, pair.username);
      flow.username = pair.username;
      addLog('preset', `已填入 Step 1 合成账号 ${pair.username}（点击 Next 继续）`);
    } else if (flow.stepIdx === 1) {
      const capInput = activeOwner.querySelector('#u4-captcha-code');
      const chk = activeOwner.querySelector('#u4-human-check');
      if (capInput) setInputValue(capInput, 'KVA7');
      if (chk) {
        chk.checked = true;
        chk.dispatchEvent(new Event('change', { bubbles: true }));
      }
      addLog('preset', '已填入 Step 2 合成人机验证（KVA7 + 勾选）');
    } else if (flow.stepIdx === 2) {
      const pwInput = activeOwner.querySelector('#u4-password');
      if (pwInput) setInputValue(pwInput, pair.password);
      addLog('preset', `已填入 Step 3 合成密码（len=${pair.password.length}，点击 Next 提交）`);
    }
  });

  function advanceFromOwner(owner, via) {
    if (flow.stepIdx === 0) {
      const val = owner.querySelector('#u4-identifier')?.value?.trim() || '';
      if (val) flow.username = val;
      addLog('u4:step1', `通过 ${via} 离开 Step 1（username=${flow.username || '(empty)'}）`);
    } else if (flow.stepIdx === 1) {
      const code = owner.querySelector('#u4-captcha-code')?.value?.trim() || '';
      const checked = Boolean(owner.querySelector('#u4-human-check')?.checked);
      addLog('u4:step2', `通过 ${via} 完成人机验证（captcha=${code || '(empty)'}, checked=${checked}）`);
    } else if (flow.stepIdx === 2) {
      const pw = owner.querySelector('#u4-password')?.value || '';
      flow.pwLen = pw.length;
      const hiddenUser = owner.querySelector('#u4-hidden-username');
      addLog(
        'u4:step3',
        `通过 ${via} 提交密码（username=${flow.username || '(empty)'}, hiddenUserInput=${Boolean(hiddenUser)}, passwordLen=${flow.pwLen}）`,
        'pass',
      );
      setScenarioStatus(scenario.id, 'filled');
    }

    flow.stepIdx += 1;
    if (flow.fullPageNav) {
      saveU4FlowState(flow);
      location.assign('./?case=U4');
      return;
    }
    renderStep();
    if (state.showAttrs) renderAttrInspector();
  }

  function renderStep() {
    presetBtn.disabled = flow.stepIdx >= scenario.steps.length;
    bar.innerHTML = '';
    scenario.steps.forEach((step, idx) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = `tab-btn${idx === flow.stepIdx ? ' active' : ''}`;
      btn.textContent = step.label;
      btn.addEventListener('click', () => {
        flow.stepIdx = idx;
        if (flow.fullPageNav) saveU4FlowState(flow);
        renderStep();
        if (state.showAttrs) renderAttrInspector();
      });
      bar.append(btn);
    });

    body.innerHTML = '';
    activeOwner = null;
    if (flow.stepIdx >= scenario.steps.length) {
      const done = document.createElement('div');
      done.className = 'form-box';
      const title = document.createElement('h2');
      title.textContent = '登录完成（模拟已登录主页）';
      const info = document.createElement('p');
      info.className = 'hint-text';
      info.textContent =
        `已采集：username=${flow.username || '(empty)'}，passwordLen=${flow.pwLen}，` +
        `submitMode=${flow.jsButtonMode ? 'JS button[type="button"]' : 'native submit'}，` +
        `hiddenUser=${flow.includeHiddenUser}，fullPageNav=${flow.fullPageNav}`;
      const note = document.createElement('p');
      note.className = 'hint-text';
      note.textContent = '观察右上角是否弹出 Keeva「保存登录信息」提示条，以及用户名是否保留。';
      const restart = document.createElement('button');
      restart.type = 'button';
      restart.className = 'primary';
      restart.style.marginTop = '10px';
      restart.textContent = '重新开始分步流程';
      restart.addEventListener('click', () => {
        clearU4FlowState();
        flow.stepIdx = 0;
        flow.username = '';
        flow.pwLen = 0;
        presetPair = null;
        renderStep();
        if (state.showAttrs) renderAttrInspector();
      });
      done.append(title, info, note, restart);
      body.append(done);
      setScenarioStatus(scenario.id, 'filled');
      return;
    }

    const baseSpec = scenario.steps[flow.stepIdx];
    const stepSpec = flow.stepIdx === 2
      ? {
          ...baseSpec,
          fields: baseSpec.fields
            .filter((f) => flow.includeHiddenUser || f.id !== 'u4-hidden-username')
            .map((f) => (f.id === 'u4-hidden-username'
              ? { ...f, value: flow.username || '' }
              : f)),
        }
      : baseSpec;

    const { box, owner } = buildFormBox(stepSpec, scenario, {
      extraTag: `[U4 Step ${flow.stepIdx + 1}]`,
      onSubmit: (submittedOwner) => {
        if (flow.jsButtonMode) return;
        advanceFromOwner(submittedOwner, 'native submit');
      },
    });
    activeOwner = owner;

    if (flow.stepIdx === 1) {
      const challengeBox = document.createElement('div');
      challengeBox.className = 'mirror-box';
      challengeBox.style.marginBottom = '10px';
      challengeBox.textContent = '合成验证码：KVA7（模拟 Google 登录中间人机验证步骤）';
      const firstField = owner.querySelector('.field');
      if (firstField) owner.insertBefore(challengeBox, firstField);
      else owner.append(challengeBox);
    }

    if (flow.stepIdx === 2) {
      const chip = document.createElement('div');
      chip.className = 'mirror-box';
      chip.style.marginBottom = '10px';
      chip.textContent = `当前账号：${flow.username || '(未在 Step 1 输入)'}`;
      const firstField = owner.querySelector('.field');
      if (firstField) owner.insertBefore(chip, firstField);
      else owner.append(chip);
    }

    if (flow.jsButtonMode) {
      const btn = owner.querySelector('button.primary');
      if (btn) {
        btn.type = 'button';
        btn.addEventListener('click', () => advanceFromOwner(owner, 'JS button[type="button"] click'));
      }
      owner.addEventListener('keydown', (event) => {
        if (event.key === 'Enter' && event.target instanceof HTMLInputElement && event.target.type !== 'checkbox') {
          event.preventDefault();
          advanceFromOwner(owner, 'JS Enter keydown');
        }
      });
    }

    body.append(box);
  }

  mount.append(controls, toggles, bar, body);
  renderStep();
}

function mountScenario(scenario) {
  runCleanups();
  $('stageTitle').textContent = `${scenario.id} · ${scenario.title}`;
  $('stageSubtitle').textContent = scenario.subtitle;

  const expectBox = $('expectBox');
  expectBox.innerHTML = '';
  const row = document.createElement('div');
  row.className = 'expect-row';
  const trigBadge = document.createElement('span');
  trigBadge.className = `badge ${scenario.expected.trigger === 'none' ? 'warn' : 'filled'}`;
  trigBadge.textContent = `trigger: ${scenario.expected.trigger}`;
  const fsBadge = document.createElement('span');
  fsBadge.className = 'badge idle';
  fsBadge.textContent = `fieldSet: ${scenario.expected.fieldSet ?? 'none'}`;
  row.append(trigBadge, fsBadge);
  const summary = document.createElement('p');
  summary.className = 'expect-summary';
  summary.textContent = scenario.expected.summary;
  expectBox.append(row, summary);

  const mount = $('stageMount');
  mount.innerHTML = '';

  switch (scenario.kind) {
    case 'multi-step':
      renderMultiStep(mount, scenario);
      break;
    case 'shadow-dom':
      renderShadowDom(mount, scenario);
      break;
    case 'iframe':
      renderIframe(mount, scenario);
      break;
    case 'spa-mutation':
      renderSpaMutation(mount, scenario);
      break;
    case 'controlled-react':
      renderControlledReact(mount, scenario);
      break;
    case 'conditional-passkey':
      renderConditionalPasskey(mount, scenario);
      break;
    case 'qr-totp':
      renderQrTotp(mount, scenario);
      break;
    case 'qr-dynamic':
      renderQrDynamic(mount, scenario);
      break;
    case 'qr-negative':
      renderQrNegative(mount, scenario);
      break;
    case 'capture-update':
    case 'capture-signup':
    case 'capture-login': {
      const controls = document.createElement('div');
      controls.className = 'control-bar';
      const { box, owner } = buildFormBox(scenario.forms[0], scenario, {
        extraTag: `[${scenario.id}]`,
        onSubmit: () => {
          setScenarioStatus(scenario.id, 'filled');
        },
      });
      const fillVals = (map, label) => {
        for (const [sel, val] of Object.entries(map)) {
          const el = owner.querySelector(sel);
          if (el) {
            el.value = val;
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
          }
        }
        addLog('preset', label);
      };
      if (scenario.kind === 'capture-update') {
        const btnOk = document.createElement('button');
        btnOk.type = 'button';
        btnOk.className = 'primary';
        btnOk.textContent = '填入合成旧/新密码（可更新 Alice）';
        btnOk.addEventListener('click', () =>
          fillVals(
            {
              '#u1-username': SYNTHETIC_SAMPLE.username,
              '#u1-current-password': SYNTHETIC_SAMPLE.password,
              '#u1-new-password': 'KeevaDemo!2027-Updated',
              '#u1-confirm-password': 'KeevaDemo!2027-Updated',
            },
            '已填入 U1 合成旧/新密码（请点 Update password 提交）',
          ),
        );
        const btnBad = document.createElement('button');
        btnBad.type = 'button';
        btnBad.textContent = '填入不一致确认密码（应不弹出）';
        btnBad.addEventListener('click', () =>
          fillVals(
            {
              '#u1-username': SYNTHETIC_SAMPLE.username,
              '#u1-current-password': SYNTHETIC_SAMPLE.password,
              '#u1-new-password': 'KeevaDemo!2027-A',
              '#u1-confirm-password': 'KeevaDemo!2027-B',
            },
            '已填入不一致的确认密码（提交应被静默忽略）',
          ),
        );
        controls.append(btnOk, btnBad);
      } else if (scenario.kind === 'capture-signup') {
        const btnNew = document.createElement('button');
        btnNew.type = 'button';
        btnNew.className = 'primary';
        btnNew.textContent = '填入随机合成新注册账号';
        btnNew.addEventListener('click', () => {
          const rand = Math.floor(100 + Math.random() * 900);
          fillVals(
            {
              '#u2-username': `signup.${rand}@localhost`,
              '#u2-new-password': `SignupDemo!${rand}`,
              '#u2-confirm-password': `SignupDemo!${rand}`,
            },
            `已填入合成新账号 signup.${rand}@localhost（请点 Create account 提交）`,
          );
        });
        controls.append(btnNew);
      } else {
        const btnNew = document.createElement('button');
        btnNew.type = 'button';
        btnNew.className = 'primary';
        btnNew.textContent = '填入未入库新账号（弹保存）';
        btnNew.addEventListener('click', () => {
          const rand = Math.floor(100 + Math.random() * 900);
          fillVals(
            { '#u3-username': `fresh.${rand}@localhost`, '#u3-password': `FreshDemo!${rand}` },
            `已填入未入库新账号 fresh.${rand}@localhost`,
          );
        });
        const btnSame = document.createElement('button');
        btnSame.type = 'button';
        btnSame.textContent = '填入 Alice 相同密码（静默 noop）';
        btnSame.addEventListener('click', () =>
          fillVals(
            { '#u3-username': SYNTHETIC_SAMPLE.username, '#u3-password': SYNTHETIC_SAMPLE.password },
            '已填入已有完全相同凭证（提交应静默不弹窗）',
          ),
        );
        const btnChanged = document.createElement('button');
        btnChanged.type = 'button';
        btnChanged.textContent = '填入 Alice 变更后密码（弹更新）';
        btnChanged.addEventListener('click', () =>
          fillVals(
            { '#u3-username': SYNTHETIC_SAMPLE.username, '#u3-password': 'KeevaDemo!2027-Login' },
            '已填入已有账号的新密码（提交应弹更新提示条）',
          ),
        );
        controls.append(btnNew, btnSame, btnChanged);
      }
      mount.append(controls, box);
      break;
    }
    case 'capture-multistep':
      renderCaptureMultiStep(mount, scenario);
      break;
    case 'passkey-create':
      renderPasskeyCreate(mount, scenario);
      break;
    case 'passkey-get':
      renderPasskeyGet(mount, scenario);
      break;
    case 'passkey-allow-exclude':
      renderPasskeyAllowExclude(mount, scenario);
      break;
    case 'passkey-edge':
      renderPasskeyEdge(mount, scenario);
      break;
    case 'fallback': {
      const note = document.createElement('div');
      note.className = 'hint-text';
      note.textContent = '提示：以下字段均无 inline 触发图标。请依次聚焦并按 Alt+Shift+K（macOS 为 Cmd+Shift+K）或点击 Keeva 扩展图标验证 fallbackRole。';
      mount.append(note);
      for (const formSpec of scenario.forms) {
        const { box } = buildFormBox(formSpec, scenario);
        mount.append(box);
      }
      break;
    }
    default: {
      if (scenario.id === 'N4') {
        const controls = document.createElement('div');
        controls.className = 'control-bar';
        const toggleDisabledBtn = document.createElement('button');
        toggleDisabledBtn.type = 'button';
        toggleDisabledBtn.textContent = '解锁 Disabled 用户名（复检动态启用）';
        const toggleInertBtn = document.createElement('button');
        toggleInertBtn.type = 'button';
        toggleInertBtn.textContent = '移除 Inert 容器属性';
        controls.append(toggleDisabledBtn, toggleInertBtn);
        mount.append(controls);

        const { box, owner } = buildFormBox(scenario.forms[0], scenario);
        mount.append(box);

        toggleDisabledBtn.addEventListener('click', () => {
          const el = owner.querySelector('#n4-disabled');
          if (!el) return;
          el.disabled = !el.disabled;
          toggleDisabledBtn.textContent = el.disabled ? '解锁 Disabled 用户名（复检动态启用）' : '重新禁用 Disabled 用户名';
          addLog('mutation', `#n4-disabled disabled=${el.disabled}`);
          if (state.showAttrs) renderAttrInspector();
        });

        toggleInertBtn.addEventListener('click', () => {
          const wrap = owner.querySelector('[data-inert-wrap="true"]');
          if (!wrap) return;
          const next = !wrap.hasAttribute('inert');
          if (next) wrap.setAttribute('inert', '');
          else wrap.removeAttribute('inert');
          toggleInertBtn.textContent = next ? '移除 Inert 容器属性' : '恢复 Inert 容器属性';
          addLog('mutation', `[inert] container inert=${next}`);
          if (state.showAttrs) renderAttrInspector();
        });
      } else {
        for (const formSpec of scenario.forms) {
          const { box } = buildFormBox(formSpec, scenario);
          mount.append(box);
        }
      }
      break;
    }
  }

  renderAttrInspector();
  renderDiagnostics();
}

function selectScenario(id) {
  const target = SCENARIOS.find((s) => s.id === id);
  if (!target) return;
  state.activeId = target.id;
  const url = new URL(location.href);
  url.searchParams.set('case', target.id);
  history.replaceState(null, '', url);
  renderCategoryTabs();
  renderScenarioList();
  mountScenario(target);
}

function init() {
  $('sampleUser').textContent = SYNTHETIC_SAMPLE.username;
  $('samplePass').textContent = SYNTHETIC_SAMPLE.password;
  $('sampleSecret').textContent = SYNTHETIC_SAMPLE.defaultTotpSecret;

  document.querySelectorAll('[data-copy]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const key = btn.getAttribute('data-copy');
      const val = SYNTHETIC_SAMPLE[key];
      if (!val) return;
      try {
        await navigator.clipboard.writeText(val);
        addLog('copy', `已复制合成参考值 ${key}`);
      } catch {
        addLog('copy', `复制 ${key} 失败（浏览器未授予剪贴板权限）`, 'warn');
      }
    });
  });

  $('prevBtn').addEventListener('click', () => {
    const list = visibleScenarios();
    const idx = list.findIndex((s) => s.id === state.activeId);
    if (list.length > 0) selectScenario(list[(idx - 1 + list.length) % list.length].id);
  });

  $('nextBtn').addEventListener('click', () => {
    const list = visibleScenarios();
    const idx = list.findIndex((s) => s.id === state.activeId);
    if (list.length > 0) selectScenario(list[(idx + 1) % list.length].id);
  });

  $('remountBtn').addEventListener('click', () => {
    mountScenario(activeScenario());
    addLog('reset', `已重置场景 ${state.activeId}`);
  });

  $('toggleAttrsBtn').addEventListener('click', () => {
    state.showAttrs = !state.showAttrs;
    $('toggleAttrsBtn').textContent = state.showAttrs ? '隐藏字段属性' : '显示字段属性';
    renderAttrInspector();
    state.iframeEl?.contentWindow?.postMessage(
      { type: 'keeva-autofill-iframe-cmd', cmd: 'toggle-attrs', showAttrs: state.showAttrs },
      location.origin,
    );
  });

  $('markPassBtn').addEventListener('click', () => {
    setScenarioStatus(state.activeId, 'pass');
    addLog('manual', `已手动标记场景 ${state.activeId} 通过`, 'pass');
  });

  $('resetStatsBtn').addEventListener('click', () => {
    state.statuses.clear();
    renderScenarioList();
    renderDiagnostics();
  });

  $('clearLogsBtn').addEventListener('click', () => {
    state.logs = [];
    renderLogs();
  });

  $('revealPasswords').addEventListener('change', (event) => {
    state.revealPasswords = Boolean(event.target.checked);
  });

  renderOriginBanner();
  const initialCase = new URLSearchParams(location.search).get('case');
  if (initialCase && SCENARIOS.some((s) => s.id === initialCase)) {
    state.activeId = initialCase;
  }
  renderCategoryTabs();
  renderScenarioList();
  mountScenario(activeScenario());
}

init();

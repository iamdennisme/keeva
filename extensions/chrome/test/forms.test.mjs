import test from 'node:test';
import assert from 'node:assert/strict';
import '../forms.js';
import { inspectCaptureFormWithWasm, inspectFormsWithWasm } from './helpers/wasm.mjs';

const { editable, extractFieldInput, materializeForm, planFor, fallbackPlanFromRole, initialField, samePlan } = globalThis.KeevaForms;
const field = (autocomplete, type = 'text', props = {}) => ({ autocomplete, type, ...props });
const user = field('username');
const password = field('current-password', 'password');
const otp = field('one-time-code');

async function inspectForm(fields, context = '') {
  const visible = fields.filter(editable);
  const ctx = typeof context === 'string'
    ? { path: context, controlLabels: [], ownerMeta: [] }
    : context;
  const reply = await inspectFormsWithWasm({
    groups: [{ context: ctx, fields: visible.map(extractFieldInput) }],
    fallbackField: null,
  });
  return materializeForm(visible, reply.groups[0]);
}

async function fallbackPlanFor(target) {
  if (!target || !editable(target)) return null;
  const reply = await inspectFormsWithWasm({ groups: [], fallbackField: extractFieldInput(target) });
  return fallbackPlanFromRole(target, reply.fallback);
}

test('forms.js contains only thin DOM helpers and zero duplicated classifier word lists', () => {
  assert.deepEqual(Object.keys(globalThis.KeevaForms).sort(), [
    'editable',
    'extractFieldInput',
    'fallbackPlanFromRole',
    'fieldHintText',
    'initialField',
    'materializeForm',
    'planFor',
    'samePlan',
  ]);
});

test('six login layouts request editable credentials and ask separately for a code via real WASM', async () => {
  for (const [fields, expected] of [
    [[user, password], 'usernamePassword'],
    [[user, password, otp], 'usernamePassword'],
    [[user], 'username'],
    [[password], 'password'],
    [[otp], 'totp'],
    [[password, otp], 'password'],
  ]) {
    const form = await inspectForm(fields, 'Sign in');
    assert.equal(planFor(form, fields[0]).fieldSet, expected);
    if (fields.includes(otp)) assert.equal(planFor(form, otp).fieldSet, 'totp');
  }
});

test('ordinary text, registration and change-password forms never expose an entry point', async () => {
  for (const [fields, context] of [
    [[field(''), field('email', 'email')], 'Subscribe'],
    [[user, password], 'Create an account'],
    [[user, password, field('new-password', 'password')], 'Sign in'],
    [[password, field('', 'password')], 'Change password'],
    [[field('current-password', 'text')], 'Sign in'],
  ])
    assert.deepEqual(await inspectForm(fields, context), {});
});

test('baidu-style login with hidden password honeypot, off autocomplete, and unlabeled username is recognized', async () => {
  const honeypot = field('off', 'password', { hidden: true });
  const baiduUser = field('off', 'text', {
    name: 'userName',
    id: 'TANGRAM__PSP_11__userName',
    placeholder: '手机号/用户名/邮箱',
  });
  const baiduPass = field('off', 'password', {
    name: 'password',
    id: 'TANGRAM__PSP_11__password',
    placeholder: '密码',
  });
  const form = await inspectForm([honeypot, baiduUser, baiduPass], {
    path: '/v2/api/',
    controlLabels: ['账号登录', '登录', '忘记密码', '立即注册'],
    ownerMeta: ['TANGRAM__PSP_11__form'],
  });
  assert.equal(form.username, baiduUser);
  assert.equal(form.password, baiduPass);
  assert.equal(planFor(form, baiduUser).fieldSet, 'usernamePassword');

  const unlabeledUser = field('nope', 'text', { name: 'acct_x1', id: 'f0' });
  const plainPass = field('false', 'password', { name: 'p0' });
  const inferred = await inspectForm([unlabeledUser, plainPass], '');
  assert.equal(inferred.username, unlabeledUser);
  assert.equal(inferred.password, plainPass);

  const searchBeforePass = field('', 'text', { name: 'search_query', placeholder: '搜索' });
  const noSearch = await inspectForm([searchBeforePass, plainPass], '');
  assert.equal(noSearch.username, undefined);
  assert.equal(noSearch.password, plainPass);
});

test('split 6-cell OTP inputs produce a single totp plan targeting all cells', async () => {
  const cells = Array.from({ length: 6 }, (_, i) =>
    field('one-time-code', 'text', { id: `otp-${i}`, maxLength: 1 }),
  );
  const form = await inspectForm(cells, 'Sign in');
  assert.equal(form.totp, cells[0]);
  assert.deepEqual(form.totpCells, cells);
  assert.deepEqual(planFor(form, cells[3]), { fieldSet: 'totp', targets: { totp: cells } });
});

test('read-only, disabled, and hidden fields cannot receive credentials', async () => {
  for (const prop of ['disabled', 'readOnly', 'hidden']) {
    const blocked = { ...user, [prop]: true };
    const form = await inspectForm([blocked, password], 'Sign in');
    assert.equal(planFor(form, password).fieldSet, 'password');
    assert.equal(planFor(form, blocked), null);
  }
});

test('a recognizable login can use common unannotated fields', async () => {
  const email = field('', 'email');
  const pass = field('', 'password');
  const form = await inspectForm([email, pass], 'Log in');
  assert.equal(planFor(form, pass).fieldSet, 'usernamePassword');
  assert.equal(initialField([await inspectForm([{ ...user, value: 'fixture' }, password, otp])]), password);
});

test('replacing a field or form owner while waiting invalidates a selection', async () => {
  const first = await inspectForm([user, password]);
  const snapshot = planFor(first, password);
  assert.equal(samePlan(snapshot, planFor(first, user)), true);
  const replaced = await inspectForm([user, { ...password }]);
  assert.equal(samePlan(snapshot, planFor(replaced, user)), false);
  assert.equal(samePlan(snapshot, planFor(replaced, otp)), false);
});

test('checkout and subscription fields on a login page cannot inherit its login role', async () => {
  assert.deepEqual(await inspectForm([field('email', 'email')], '/login Subscribe to updates'), {});
  assert.deepEqual(await inspectForm([field('cc-number', 'text', { name: 'login' })], '/login'), {});
});

test('forms.js enforces DOM grouping and visibility host facts outside Rust classification', async () => {
  const hiddenByInert = field('username', 'text', {
    closest: (selector) => (selector.includes('[inert]') ? {} : null),
  });
  const invisibleRect = field('username', 'text', {
    getBoundingClientRect: () => ({ width: 0, height: 24 }),
    checkVisibility: () => true,
  });
  const invisibleStyle = field('one-time-code', 'text', {
    getBoundingClientRect: () => ({ width: 120, height: 24 }),
    checkVisibility: () => false,
  });
  const visiblePass = field('current-password', 'password', {
    getBoundingClientRect: () => ({ width: 120, height: 24 }),
    checkVisibility: () => true,
  });
  const form = await inspectForm([hiddenByInert, invisibleRect, invisibleStyle, visiblePass], 'Sign in');
  assert.deepEqual(form, { password: visiblePass });
  assert.deepEqual(await inspectForm([visiblePass, { ...visiblePass }], 'Sign in'), {});
});

test('formless password login with plain id=name username field plans usernamePassword fill', async () => {
  const u = field('', 'text', { id: 'name' });
  const p = field('', 'password', { id: 'password' });
  const agree = field('', 'checkbox');
  const form = await inspectForm([u, p, agree], '/nuke/account_copy.html');
  assert.deepEqual(form, { username: u, password: p });
  assert.deepEqual(planFor(form, u), {
    fieldSet: 'usernamePassword',
    targets: { username: u, password: p },
  });
});

test('non-login verification OTP fields (including GitHub sudo mode) are recognized without false positives', async () => {
  const githubSudoAppOtp = field('off', 'text', {
    name: 'app_otp',
    id: 'app_totp',
    placeholder: 'XXXXXX',
    inputMode: 'numeric',
  });
  const sudoForm = await inspectForm([githubSudoAppOtp], '/sessions/sudo Confirm access Verify');
  assert.equal(sudoForm.totp, githubSudoAppOtp);
  assert.deepEqual(planFor(sudoForm, githubSudoAppOtp), {
    fieldSet: 'totp',
    targets: { totp: githubSudoAppOtp },
  });

  const maskedOnly = field('off', 'text', { placeholder: 'XXXXXX', inputMode: 'numeric' });
  const maskedForm = await inspectForm([maskedOnly], '/settings/tokens Confirm access Verify /sessions/sudo');
  assert.equal(maskedForm.totp, maskedOnly);

  const twoFactor = field('', 'text', { name: 'two_factor_code' });
  assert.equal((await inspectForm([twoFactor], '')).totp, twoFactor);

  const cjkOtp = field('', 'text', { placeholder: '请输入一次性密码' });
  assert.equal((await inspectForm([cjkOtp], '/security/check')).totp, cjkOtp);

  const labelOnly = field('off', 'text', {
    name: 'code',
    labels: [{ textContent: 'Authentication code' }],
  });
  assert.equal((await inspectForm([labelOnly], '/settings/security')).totp, labelOnly);

  for (const [candidate, description] of [
    [field('search', 'text', { name: 'q', placeholder: 'Search' }), '/search Verify'],
    [field('', 'text', { name: 'postal_code', placeholder: '000000' }), '/address Verify'],
    [field('', 'text', { name: 'zip', placeholder: 'XXXXXX' }), 'Confirm access Verify'],
    [field('', 'text', { name: 'promo_code', placeholder: 'Enter coupon code' }), 'Verify'],
    [field('', 'text', { name: 'captcha_code', placeholder: '图形验证码' }), 'Sign in Verify'],
    [field('', 'text', { name: 'cvv', placeholder: '000000' }), 'Verify'],
    [field('', 'text', { name: 'code', placeholder: 'Project code' }), '/settings/profile Save'],
    [field('', 'text', { name: 'user_code' }), '/login Sign in'],
    [field('off', 'text', { name: 'app_otp', placeholder: 'XXXXXX' }), 'Create an account'],
    [field('off', 'text', { name: 'app_otp', placeholder: 'XXXXXX' }), 'Change password'],
  ]) {
    assert.equal(
      (await inspectForm([candidate], description)).totp,
      undefined,
      `unexpected totp for ${JSON.stringify({ candidate, description })}`,
    );
  }
});

test('fallbackPlanFromRole via real WASM routes OTP-like inputs to totp instead of username', async () => {
  const sudoOtp = field('off', 'text', { name: 'app_otp', placeholder: 'XXXXXX', inputMode: 'numeric' });
  assert.deepEqual(await fallbackPlanFor(sudoOtp), { fieldSet: 'totp', targets: { totp: sudoOtp } });

  const maskedOtp = field('off', 'text', { placeholder: 'XXXXXX' });
  assert.deepEqual(await fallbackPlanFor(maskedOtp), { fieldSet: 'totp', targets: { totp: maskedOtp } });

  const numericSix = field('off', 'number', { maxLength: 6, inputMode: 'numeric' });
  assert.deepEqual(await fallbackPlanFor(numericSix), { fieldSet: 'totp', targets: { totp: numericSix } });

  const passwordOtp = field('one-time-code', 'password');
  assert.deepEqual(await fallbackPlanFor(passwordOtp), { fieldSet: 'totp', targets: { totp: passwordOtp } });

  const obscureText = field('', 'text', { name: 'x9a2', id: 'f0' });
  assert.deepEqual(await fallbackPlanFor(obscureText), { fieldSet: 'username', targets: { username: obscureText } });

  const plainNumber = field('', 'number', { name: 'quantity' });
  assert.equal(await fallbackPlanFor(plainNumber), null);
});

test('email address labels and Chinese 邮箱地址 remain recognized in autofill and capture via real WASM', async () => {
  const emailField = field('', 'email', {
    name: 'username',
    id: 'inputEmail',
    placeholder: 'name@example.com',
    labels: [{ textContent: 'Email Address' }],
  });
  const passField = field('off', 'password', {
    name: 'password',
    id: 'inputPassword',
    placeholder: 'Password',
    labels: [{ textContent: 'Password' }],
  });
  const dedirockContext = {
    path: '/index.php/login',
    controlLabels: ['Login'],
    ownerMeta: ['https://billing.dedirock.com/index.php/login'],
  };
  const dedirockForm = await inspectForm([emailField, passField], dedirockContext);
  assert.equal(dedirockForm.username, emailField);
  assert.equal(dedirockForm.password, passField);
  assert.equal(planFor(dedirockForm, emailField).fieldSet, 'usernamePassword');
  assert.deepEqual(
    await inspectCaptureFormWithWasm({
      context: dedirockContext,
      fields: [emailField, passField].map(extractFieldInput),
    }),
    { kind: 'login', username: 0, currentPassword: null, newPassword: 1, confirmPassword: null },
  );

  const zhEmail = field('', 'text', { placeholder: '请输入邮箱地址' });
  const zhContext = { path: '/login', controlLabels: ['登录'], ownerMeta: [] };
  const zhForm = await inspectForm([zhEmail, passField], zhContext);
  assert.equal(zhForm.username, zhEmail);
  assert.equal(zhForm.password, passField);
  assert.equal(
    (
      await inspectCaptureFormWithWasm({
        context: zhContext,
        fields: [zhEmail, passField].map(extractFieldInput),
      })
    ).username,
    0,
  );

  for (const label of ['Street Address', '收货地址']) {
    const addr = field('', 'text', { labels: [{ textContent: label }] });
    const ctx = { path: '/login', controlLabels: ['Login'], ownerMeta: [] };
    assert.equal((await inspectForm([addr, passField], ctx)).username, undefined, label);
    assert.equal(
      (
        await inspectCaptureFormWithWasm({
          context: ctx,
          fields: [addr, passField].map(extractFieldInput),
        })
      ).username,
      null,
      label,
    );
  }
});

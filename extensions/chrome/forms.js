(() => {
  'use strict';

  function fieldHintText(field) {
    const ariaLabel = typeof field.getAttribute === 'function' ? field.getAttribute('aria-label') : field.ariaLabel;
    const labelTexts = field.labels ? Array.from(field.labels, (label) => String(label?.textContent || '').trim()) : [];
    return [field.name, field.id, field.placeholder, ariaLabel, ...labelTexts].filter(Boolean).join(' ');
  }

  function editable(field) {
    if (
      !field ||
      field.disabled ||
      field.hidden ||
      field.readOnly ||
      field.matches?.(':disabled') ||
      field.closest?.('[inert],[hidden],[aria-hidden="true"]')
    )
      return false;
    if (!field.getBoundingClientRect) return true;
    const rect = field.getBoundingClientRect();
    return (
      rect.width > 0 &&
      rect.height > 0 &&
      (typeof field.checkVisibility !== 'function' ||
        field.checkVisibility({ visibilityProperty: true, opacityProperty: true }))
    );
  }

  function extractFieldInput(field) {
    const inputMode = String(
      field.inputMode || (typeof field.getAttribute === 'function' ? field.getAttribute('inputmode') : '') || '',
    );
    const pattern = String(
      field.pattern || (typeof field.getAttribute === 'function' ? field.getAttribute('pattern') : '') || '',
    );
    const rawMax = Number(field.maxLength);
    return {
      type: String(field.type || ''),
      autocomplete: String(field.autocomplete || ''),
      hints: fieldHintText(field),
      inputMode,
      pattern,
      maxLength: Number.isInteger(rawMax) ? rawMax : -1,
    };
  }

  function materializeForm(visibleFields, result) {
    const form = {};
    if (!result || !Array.isArray(visibleFields)) return form;
    if (Number.isInteger(result.username) && visibleFields[result.username]) {
      form.username = visibleFields[result.username];
    }
    if (Number.isInteger(result.password) && visibleFields[result.password]) {
      form.password = visibleFields[result.password];
    }
    if (Number.isInteger(result.totp) && visibleFields[result.totp]) {
      form.totp = visibleFields[result.totp];
    }
    if (Array.isArray(result.totpCells) && result.totpCells.length > 0) {
      const cells = result.totpCells.map((idx) => visibleFields[idx]).filter(Boolean);
      if (cells.length === result.totpCells.length) {
        form.totpCells = cells;
      }
    }
    return form;
  }

  function initialField(forms) {
    const fields = ['username', 'password', 'totp'].flatMap((role) =>
      forms.map((form) => form[role]).filter(Boolean),
    );
    return fields.find((field) => !field.value) || fields[0] || null;
  }

  function planFor(form, field) {
    if (!field || !form) return null;
    if (field === form.totp || form.totpCells?.includes(field)) {
      return { fieldSet: 'totp', targets: { totp: form.totpCells || field } };
    }
    if (field !== form.username && field !== form.password) return null;
    const targets = {};
    if (form.username) targets.username = form.username;
    if (form.password) targets.password = form.password;
    return {
      fieldSet: form.username && form.password ? 'usernamePassword' : Object.keys(targets)[0],
      targets,
    };
  }

  function fallbackPlanFromRole(field, role) {
    if (!field || !editable(field)) return null;
    if (role === 'totp') return { fieldSet: 'totp', targets: { totp: field } };
    if (role === 'password') return { fieldSet: 'password', targets: { password: field } };
    if (role === 'username') return { fieldSet: 'username', targets: { username: field } };
    return null;
  }

  function sameTarget(a, b) {
    if (a === b) return true;
    return Array.isArray(a) && Array.isArray(b) && a.length === b.length && a.every((item, idx) => item === b[idx]);
  }

  function samePlan(a, b) {
    return Boolean(
      a &&
        b &&
        a.fieldSet === b.fieldSet &&
        Object.keys(a.targets).length === Object.keys(b.targets).length &&
        Object.keys(a.targets).every((role) => sameTarget(a.targets[role], b.targets[role])),
    );
  }

  globalThis.KeevaForms = Object.freeze({
    editable,
    fieldHintText,
    extractFieldInput,
    materializeForm,
    planFor,
    fallbackPlanFromRole,
    initialField,
    samePlan,
  });
})();

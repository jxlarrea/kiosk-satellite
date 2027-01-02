import { api, cmd, state } from './core.js';
import { deviceOperationError, haText, messageLanguage, t } from './localization.js';
import { banner, copyBox, hintRow, messageBox, modalShell } from './widgets.js';

const UPLOAD_ICON = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor"'
  + ' stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<path d="M12 16V4m-4 4 4-4 4 4M4 16v4h16v-4"/></svg>';

function el(tag, content = '', className = '') {
  const node = document.createElement(tag);
  if (content) node.textContent = content;
  if (className) node.className = className;
  return node;
}

function btn(label, className, onClick) {
  const node = el('button', label, className);
  node.type = 'button';
  node.addEventListener('click', onClick);
  return node;
}

function formField(label, control, hint = '') {
  const wrap = document.createElement(control.tagName === 'BUTTON' ? 'div' : 'label');
  wrap.className = 'form-field';
  wrap.append(el('span', label, 'desc'), control);
  if (hint) wrap.append(el('span', hint, 'desc'));
  return wrap;
}

function arrayBufferToBase64(buffer) {
  const bytes = new Uint8Array(buffer);
  const chunk = 0x8000;
  let binary = '';
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

function formatCertDate(iso) {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return d.toLocaleDateString(messageLanguage(), {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
  });
}

export async function loadHaClientCertInfo() {
  try {
    const res = await cmd('haClientCertificate', {});
    if (res?.ok && res.data && typeof res.data === 'object') {
      return res.data;
    }
  } catch (_) {}
  return { configured: false };
}

export function openImportHaClientCertModal({ onImported } = {}) {
  let pending = false;
  let mode = 'file';
  let pickedBytesBase64 = null;

  const shell = modalShell({
    title: haText('Import client certificate'),
    width: 560,
    onDismiss: () => { if (!pending) shell.close(); },
  });

  const segScroll = el('div', '', 'seg-scroll edge-fade-x');
  const seg = el('div', '', 'seg');
  const tabFile = btn(haText('Certificate file'), 'active', () => switchMode('file'));
  const tabPem = btn(haText('Paste PEM'), '', () => switchMode('pem'));
  seg.append(tabFile, tabPem);
  segScroll.append(seg);

  const lead = hintRow('');
  const leadText = lead.querySelector('span');
  const form = el('form', '', 'modal-form tls-import');

  // File mode controls
  const fileBtn = el('button', '', 'dp-field');
  fileBtn.type = 'button';
  const fileIcon = el('span', '', 'dp-field-icon');
  fileIcon.innerHTML = UPLOAD_ICON;
  const fileText = el('span', haText('Choose file'), 'dp-field-text placeholder');
  fileBtn.append(fileIcon, fileText);

  const fileInput = document.createElement('input');
  fileInput.type = 'file';
  fileInput.accept = '.p12,.pfx,.pem,.crt,.cer,application/x-pkcs12,application/x-pem-file';
  fileInput.hidden = true;

  fileBtn.addEventListener('click', () => {
    if (!pending) fileInput.click();
  });

  async function acceptFile(file) {
    if (!file) return;
    const buffer = await file.arrayBuffer();
    pickedBytesBase64 = arrayBufferToBase64(buffer);
    fileText.textContent = file.name;
    fileText.classList.remove('placeholder');
    fileIcon.classList.add('primary');
    clearIssue();
  }

  fileInput.addEventListener('change', () => {
    const file = fileInput.files?.[0];
    if (file) acceptFile(file);
  });
  fileBtn.addEventListener('dragover', (e) => e.preventDefault());
  fileBtn.addEventListener('drop', (e) => {
    e.preventDefault();
    if (pending) return;
    const file = e.dataTransfer?.files?.[0];
    if (file) acceptFile(file);
  });

  const filePassInput = el('input', '', 'field');
  filePassInput.type = 'password';
  filePassInput.placeholder = haText('Leave blank if not password-protected');
  filePassInput.autocomplete = 'new-password';
  const filePassWrap = formField(haText('Password'), filePassInput);

  // PEM mode controls
  const makeTextarea = (label) => {
    const area = el('textarea', '', 'field');
    area.rows = 4;
    area.autocomplete = 'off';
    area.spellcheck = false;
    return { wrap: formField(haText(label), area), area };
  };
  const certField = makeTextarea('Certificate chain (PEM)');
  const keyField = makeTextarea('Private key (PEM)');
  const pemPassInput = el('input', '', 'field');
  pemPassInput.type = 'password';
  pemPassInput.placeholder = haText('Leave blank if not password-protected');
  pemPassInput.autocomplete = 'new-password';
  const pemPassWrap = formField(haText('Private key password (optional)'), pemPassInput);

  const issue = el('div');
  issue.setAttribute('role', 'alert');
  issue.hidden = true;

  function clearIssue() {
    issue.replaceChildren();
    issue.hidden = true;
  }

  function showIssue(msg) {
    issue.replaceChildren(banner(msg, { error: true }));
    issue.hidden = false;
  }

  form.append(fileBtn, fileInput, filePassWrap, certField.wrap, keyField.wrap, pemPassWrap, issue);
  shell.body.append(segScroll, lead, form);

  const cancelBtn = btn(haText('Cancel'), 'btn-text', () => {
    if (!pending) shell.close();
  });
  const importBtn = btn(haText('Import'), 'btn-primary', () => form.requestSubmit());
  shell.foot.append(cancelBtn, importBtn);

  function switchMode(next) {
    if (pending) return;
    mode = next;
    const isFile = mode === 'file';
    tabFile.classList.toggle('active', isFile);
    tabPem.classList.toggle('active', !isFile);
    fileBtn.classList.toggle('hidden', !isFile);
    filePassWrap.classList.toggle('hidden', !isFile);
    certField.wrap.classList.toggle('hidden', isFile);
    keyField.wrap.classList.toggle('hidden', isFile);
    pemPassWrap.classList.toggle('hidden', isFile);
    leadText.textContent = isFile
      ? haText('Select a PKCS#12 bundle (.p12 or .pfx) or a combined PEM file issued for this device.')
      : haText('Paste the PEM certificate chain and private key, such as from Cloudflare Zero Trust or OpenSSL.');
    clearIssue();
  }
  switchMode('file');

  function setDisabled(disabled) {
    pending = disabled;
    tabFile.disabled = tabPem.disabled = fileBtn.disabled = disabled;
    filePassInput.disabled = certField.area.disabled = keyField.area.disabled = pemPassInput.disabled = disabled;
    cancelBtn.disabled = importBtn.disabled = disabled;
  }

  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    if (pending) return;
    clearIssue();

    let payload;
    if (mode === 'file') {
      if (!pickedBytesBase64) {
        showIssue(haText('Select a certificate file first.'));
        return;
      }
      payload = { pkcs12: pickedBytesBase64 };
      if (filePassInput.value) payload.password = filePassInput.value;
    } else {
      if (!certField.area.value.trim() || !keyField.area.value.trim()) {
        showIssue(haText('This field is required.'));
        return;
      }
      payload = {
        certificate: certField.area.value,
        privateKey: keyField.area.value,
      };
      if (pemPassInput.value) payload.password = pemPassInput.value;
    }

    setDisabled(true);
    try {
      const res = await cmd('importHaClientCertificate', payload);
      if (!res?.ok) {
        throw new Error(res?.error || t('tlsCertificateOperationFailed'));
      }
      filePassInput.value = '';
      pemPassInput.value = '';
      keyField.area.value = '';
      shell.close();
      if (onImported) await onImported(res.data);
    } catch (err) {
      showIssue(deviceOperationError(err.message || String(err)));
      setDisabled(false);
    }
  });
}

export function openManageHaClientCertModal(initialInfo, { onChanged } = {}) {
  let info = initialInfo;
  let pending = false;

  const shell = modalShell({
    title: haText('Client certificate'),
    width: 520,
    onDismiss: () => { if (!pending) shell.close(); },
  });

  const form = el('div', '', 'modal-form');
  const detailsBox = el('div', '', 'plugin-list-box');
  const hostsInput = el('input', '', 'field');
  hostsInput.type = 'text';
  hostsInput.autocomplete = 'off';
  hostsInput.spellcheck = false;
  hostsInput.value = info.additionalHosts ?? ((state.settings || []).find((s) => s.key === 'ha.mtls_hosts')?.value || '');
  const hostsWrap = formField(
    haText('Additional hosts (optional)'),
    hostsInput,
    haText('Other hosts behind the same mTLS proxy, such as *.example.com or ma.example.com.'),
  );

  const issue = el('div');
  issue.setAttribute('role', 'alert');
  issue.hidden = true;

  form.append(detailsBox, hostsWrap, issue);
  shell.body.append(form);

  function paintDetails() {
    detailsBox.replaceChildren();
    const makeRow = (label, value, color = '') => {
      const row = el('div', '', 'row');
      const labelBox = el('div', '', 'info');
      labelBox.append(el('div', label, 'name'));
      const val = el('span', value);
      if (color) val.style.color = color;
      row.append(labelBox, val);
      return row;
    };
    detailsBox.append(
      makeRow(haText('Issued to'), info.subject || ''),
      makeRow(haText('Issued by'), info.issuer || ''),
      makeRow(
        haText('Expires'),
        formatCertDate(info.expires),
        info.expired ? 'var(--error)' : info.expiringSoon ? 'var(--warn)' : '',
      ),
    );
    const fpRow = el('div', '', 'row tls-fingerprint');
    const fpInfo = el('div', '', 'info');
    fpInfo.append(el('div', haText('SHA-256 fingerprint'), 'name'));
    fpRow.append(fpInfo, copyBox(info.fingerprint || '').el);
    detailsBox.append(fpRow);
  }
  paintDetails();

  const removeBtn = btn(haText('Remove'), 'btn-text danger', async () => {
    if (pending) return;
    const choice = await messageBox({
      title: haText('Remove client certificate'),
      message: haText('Remove this client certificate? Connections to servers that require mTLS will stop working until another certificate is imported.'),
      buttons: [haText('Cancel'), haText('Remove')],
      buttonText: (s) => s,
    });
    if (choice !== haText('Remove')) return;
    pending = true;
    removeBtn.disabled = replaceBtn.disabled = doneBtn.disabled = hostsInput.disabled = true;
    try {
      const res = await cmd('removeHaClientCertificate', {});
      if (!res?.ok) throw new Error(res?.error || t('tlsCertificateOperationFailed'));
      shell.close();
      if (onChanged) await onChanged({ configured: false });
    } catch (err) {
      issue.replaceChildren(banner(deviceOperationError(err.message || String(err)), { error: true }));
      issue.hidden = false;
      pending = false;
      removeBtn.disabled = replaceBtn.disabled = doneBtn.disabled = hostsInput.disabled = false;
    }
  });

  const replaceBtn = btn(haText('Replace'), 'btn-ghost', () => {
    if (pending) return;
    openImportHaClientCertModal({
      onImported: async (nextInfo) => {
        info = nextInfo;
        paintDetails();
        if (onChanged) await onChanged(nextInfo);
      },
    });
  });

  const doneBtn = btn(haText('Done'), 'btn-primary', async () => {
    if (pending) return;
    issue.replaceChildren();
    issue.hidden = true;
    pending = true;
    removeBtn.disabled = replaceBtn.disabled = doneBtn.disabled = hostsInput.disabled = true;
    try {
      const res = await api('/api/settings', {
        method: 'PATCH',
        body: JSON.stringify({ 'ha.mtls_hosts': hostsInput.value.trim() }),
      });
      const out = await res.json().catch(() => ({}));
      if ((out.rejected || []).includes('ha.mtls_hosts')) {
        throw new Error(haText('Enter hostnames or wildcard domains such as *.example.com, separated by commas.'));
      }
      const trimmedHosts = hostsInput.value.trim();
      info.additionalHosts = trimmedHosts;
      const existing = (state.settings || []).find((s) => s.key === 'ha.mtls_hosts');
      if (existing) existing.value = trimmedHosts;
      shell.close();
      if (onChanged) await onChanged(info);
    } catch (err) {
      issue.replaceChildren(banner(err.message || String(err), { error: true }));
      issue.hidden = false;
      pending = false;
      removeBtn.disabled = replaceBtn.disabled = doneBtn.disabled = hostsInput.disabled = false;
    }
  });

  shell.foot.append(removeBtn, replaceBtn, doneBtn);
}

/**
 * Builds the Client certificate card for Step 2 of the Setup Wizard.
 */
export function createHaClientCertSection({ isSetup = false, getUrl, onChanged } = {}) {
  const fragment = document.createElement('div');
  fragment.className = isSetup ? 'card rows' : '';
  const row = el('div', '', 'row');
  row.dataset.anchor = 'x:ha_client_cert';
  const infoCol = el('div', '', 'info');
  const nameEl = el('div', haText('Client certificate'), 'name');
  const descEl = el('div', '', 'desc');
  infoCol.append(nameEl, descEl);
  const actionBtn = btn('', 'btn-ghost', () => openAction());
  row.append(infoCol, actionBtn);
  fragment.append(row);

  let certInfo = { configured: false };
  let warnEl = null;
  let forceVisible = false;

  function openAction() {
    if (certInfo.configured) {
      openManageHaClientCertModal(certInfo, {
        onChanged: async (next) => {
          certInfo = next || await loadHaClientCertInfo();
          paint();
          if (onChanged) await onChanged(certInfo);
        },
      });
    } else {
      openImportHaClientCertModal({
        onImported: async (next) => {
          certInfo = next || await loadHaClientCertInfo();
          paint();
          if (onChanged) await onChanged(certInfo);
        },
      });
    }
  }

  function paint() {
    warnEl?.remove();
    warnEl = null;

    const rawUrl = String(getUrl ? getUrl() : '').trim();
    const lowerUrl = rawUrl.toLowerCase();
    const isHttps = lowerUrl.startsWith('https://');
    const isPlainHttp = lowerUrl.startsWith('http://');
    const configured = certInfo.configured === true;

    if (isSetup) {
      const visible = configured || isHttps || forceVisible;
      fragment.classList.toggle('hidden', !visible);
    }

    const enabled = configured || !isPlainHttp || isSetup;
    actionBtn.disabled = !enabled;
    row.style.opacity = enabled ? '' : '.55';

    const dateText = configured ? formatCertDate(certInfo.expires) : '';
    const subject = (certInfo.subject || '').trim() || haText('Client certificate');

    descEl.style.color = '';
    if (configured) {
      descEl.textContent = certInfo.expired
        ? t('haClientCertExpiredSummary', { subject, date: dateText })
        : t('haClientCertSummary', { subject, date: dateText });
      if (certInfo.expired) descEl.style.color = 'var(--error)';
      else if (certInfo.expiringSoon) descEl.style.color = 'var(--warn)';
    } else if (isSetup) {
      descEl.textContent = haText('Optional, for servers requiring mTLS');
    } else if (isPlainHttp) {
      descEl.textContent = haText('Available only for HTTPS URLs.');
    } else {
      descEl.textContent = haText('None');
    }

    actionBtn.textContent = configured
      ? haText(isSetup ? 'Change' : 'Manage')
      : haText('Import');

    if (configured && (certInfo.expired || certInfo.expiringSoon)) {
      const notice = certInfo.expired
        ? t('haClientCertExpiredNotice', { date: dateText })
        : t('haClientCertExpiringNotice', { date: dateText });
      warnEl = hintRow(notice, { warn: true });
      fragment.append(warnEl);
    }
  }

  async function refresh() {
    certInfo = await loadHaClientCertInfo();
    paint();
  }

  paint();
  refresh();

  return {
    el: fragment,
    refresh,
    updateUrl: () => paint(),
    revealForError: () => {
      forceVisible = true;
      paint();
    },
  };
}

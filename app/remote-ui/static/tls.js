import { api, cmd, state } from './core.js';
import { openImportHaClientCertModal } from './ha_client_cert.js';
import { deviceOperationError, deviceText, haText, messageLanguage } from './localization.js';
import { banner, copyBox, hintRow, messageBox, modalShell } from './widgets.js';

const UPLOAD_ICON = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor"'
  + ' stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<path d="M12 16V4m-4 4 4-4 4 4M4 16v4h16v-4"/></svg>';

function arrayBufferToBase64(buffer) {
  const bytes = new Uint8Array(buffer);
  const chunk = 0x8000;
  let binary = '';
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

const text = deviceText;
function element(tag, content = '', className = '') {
  const node = document.createElement(tag);
  if (content) node.textContent = content;
  if (className) node.className = className;
  return node;
}
function button(label, style, action) {
  const node = element('button', text(label), style);
  node.type = 'button';
  node.addEventListener('click', action);
  return node;
}
async function command(name, params = {}) {
  const result = await cmd(name, params);
  if (!result?.ok) throw new Error(result?.error || text('Certificate operation failed.'));
  return result.data;
}
function formatDate(iso) {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return d.toLocaleDateString(messageLanguage(), { year: 'numeric', month: 'short', day: 'numeric' });
}

export function renderTlsSettings(root) {
  const panel = element('div', '', 'tls-panel');
  root.append(panel);
  let busy = false;
  let info = null;
  let clientInfo = { configured: false };
  let caInfo = { authorities: [] };

  const error = element('div');
  error.setAttribute('role', 'alert');

  const serverHeading = element('h2', text('Server Certificate'), 'card-title');
  const serverCard = element('div', '', 'card');

  const clientHeading = element('h2', text('Client Certificate (mTLS)'), 'card-title');
  clientHeading.dataset.anchor = 'x:mtls_client_cert';
  const clientCard = element('div', '', 'card');

  const caHeading = element('h2', text('Certificate Authorities'), 'card-title');
  caHeading.dataset.anchor = 'x:ca_certificates';
  const caCard = element('div', '', 'card');

  // Persistent master Enable mTLS switch row so toggling never recreates the
  // switch node or interrupts its thumb transition.
  const enableRow = element('div', '', 'row');
  const enableInfo = element('div', '', 'info');
  enableInfo.append(
    element('div', text('Enable mTLS'), 'name'),
    element('div', text('Present the client certificate to configured hosts that request mutual TLS.'), 'desc'),
  );
  const enableSwLabel = element('label', '', 'switch');
  const enableInput = document.createElement('input');
  enableInput.type = 'checkbox';
  enableSwLabel.append(enableInput, element('span', '', 'slider'));
  enableRow.append(enableInfo, enableSwLabel);
  clientCard.append(enableRow);

  panel.append(error, serverHeading, serverCard, clientHeading, clientCard, caHeading, caCard);

  let useHaInput = null;
  let hostsInput = null;

  function settingVal(key, fallback) {
    const found = (state.settings || []).find(s => s.key === key);
    return found !== undefined ? found.value : fallback;
  }
  function setCachedSetting(key, val) {
    const found = (state.settings || []).find(s => s.key === key);
    if (found) found.value = val;
  }
  function currentMtlsEnabled() {
    if (typeof clientInfo.enabled === 'boolean') return clientInfo.enabled;
    return Boolean(settingVal('ha.mtls_enabled', false));
  }

  enableInput.addEventListener('change', async () => {
    const next = enableInput.checked;
    clientInfo.enabled = next;
    setCachedSetting('ha.mtls_enabled', next);
    paintClientDetails();
    await api('/api/settings', {
      method: 'PATCH',
      body: JSON.stringify({ 'ha.mtls_enabled': next }),
    });
  });

  async function runServer(action) {
    if (busy) return;
    busy = true;
    serverCard.querySelectorAll('button, input').forEach(node => { node.disabled = true; });
    error.replaceChildren();
    try { await action(); }
    catch (e) { error.replaceChildren(banner(deviceOperationError(e.message), { error: true })); }
    finally { busy = false; if (panel.isConnected) paintServerCard(); }
  }

  async function runClient(action) {
    if (busy) return;
    busy = true;
    clientCard.querySelectorAll('button, input').forEach(node => { node.disabled = true; });
    error.replaceChildren();
    try { await action(); }
    catch (e) { error.replaceChildren(banner(deviceOperationError(e.message), { error: true })); }
    finally { busy = false; if (panel.isConnected) paintClientCard(); }
  }

  async function runCa(action) {
    if (busy) return;
    busy = true;
    caCard.querySelectorAll('button, input').forEach(node => { node.disabled = true; });
    error.replaceChildren();
    try { await action(); }
    catch (e) { error.replaceChildren(banner(deviceOperationError(e.message), { error: true })); }
    finally { busy = false; if (panel.isConnected) paintCaCard(); }
  }

  function actionRow(title, description, label, action, disabled = false) {
    const row = element('div', '', 'row device-action-row');
    const descriptionBox = element('div', '', 'info');
    descriptionBox.append(element('div', text(title), 'name'), element('div', text(description), 'desc'));
    const control = button(label, 'btn-ghost', action);
    control.disabled = disabled || busy;
    row.append(descriptionBox, control);
    return row;
  }
  function valueRow(title, value, color = '') {
    const row = element('div', '', 'row');
    const label = element('div', '', 'info');
    label.append(element('div', text(title), 'name'));
    const val = element('span', value);
    if (color) val.style.color = color;
    row.append(label, val);
    return row;
  }
  function download() {
    const link = document.createElement('a');
    const url = URL.createObjectURL(new Blob([info.certificate], { type: 'application/x-pem-file' }));
    link.href = url;
    link.download = 'kiosk-satellite.pem';
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }
  function openImport() {
    let pending = false;
    const shell = modalShell({ title: text('Import certificate'), width: 560,
      onDismiss: () => { if (!pending) shell.close(); } });
    shell.body.append(hintRow(text('Paste the PEM certificate chain and its unencrypted private key. They are validated before replacing the current certificate.')));
    const form = element('form', '', 'modal-form tls-import');
    const field = (label) => {
      const row = element('label', '', 'form-field');
      row.append(element('span', text(label), 'desc'));
      const input = element('textarea', '', 'field');
      input.rows = 4;
      input.required = true;
      input.autocomplete = 'off';
      input.spellcheck = false;
      row.append(input);
      form.append(row);
      return input;
    };
    const certificate = field('Certificate chain (PEM)');
    const privateKey = field('Private key (PEM)');
    const issue = element('div');
    issue.setAttribute('role', 'alert');
    form.append(issue);
    shell.body.append(form);
    const cancel = button('Cancel', 'btn-text', () => shell.close());
    const save = button('Import', 'btn-primary', () => form.requestSubmit());
    shell.foot.append(cancel, save);
    form.addEventListener('submit', async event => {
      event.preventDefault();
      if (pending || !form.reportValidity()) return;
      pending = true;
      cancel.disabled = save.disabled = certificate.disabled = privateKey.disabled = true;
      issue.replaceChildren();
      try {
        info = await command('importTlsCertificate', { certificate: certificate.value, privateKey: privateKey.value });
        privateKey.value = '';
        shell.close();
        if (panel.isConnected) paintServerCard();
      } catch (e) {
        issue.replaceChildren(banner(deviceOperationError(e.message), { error: true }));
      } finally {
        pending = false;
        cancel.disabled = save.disabled = certificate.disabled = privateKey.disabled = false;
      }
    });
    certificate.focus();
  }
  async function replace() {
    const choice = await messageBox({
      title: text('Replace certificate'),
      message: text('Generate a new private key and certificate? Active encrypted connections will close. Browsers may ask you to accept the new certificate.'),
      buttons: ['Cancel', 'Replace'],
    });
    if (choice === 'Replace') runServer(async () => { info = await command('replaceTlsIdentity'); });
  }
  function openClientImport() {
    openImportHaClientCertModal({
      onImported: async (next) => {
        clientInfo = next || await command('haClientCertificate');
        setCachedSetting('ha.mtls_enabled', clientInfo.enabled ?? true);
        document.dispatchEvent(new CustomEvent('ks-client-cert', { detail: clientInfo }));
        if (panel.isConnected) paintClientCard();
      },
    });
  }
  async function removeClient() {
    const choice = await messageBox({
      title: text('Remove client certificate'),
      message: text('Remove this client certificate? Connections to servers that require mTLS will stop working until another certificate is imported.'),
      buttons: ['Cancel', 'Remove'],
    });
    if (choice === 'Remove') {
      runClient(async () => {
        clientInfo = await command('removeHaClientCertificate');
        document.dispatchEvent(new CustomEvent('ks-client-cert', { detail: clientInfo }));
      });
    }
  }

  function openCaImport() {
    let pending = false;
    let mode = 'file';
    let pickedBase64 = null;

    const shell = modalShell({
      title: text('Import CA certificate'),
      width: 560,
      onDismiss: () => { if (!pending) shell.close(); },
    });

    const segScroll = element('div', '', 'seg-scroll edge-fade-x');
    const seg = element('div', '', 'seg');
    const tabFile = element('button', haText('Certificate file'), 'active');
    tabFile.type = 'button';
    const tabPem = element('button', haText('Paste PEM'), '');
    tabPem.type = 'button';
    seg.append(tabFile, tabPem);
    segScroll.append(seg);

    const lead = hintRow('');
    const leadText = lead.querySelector('span');
    const form = element('form', '', 'modal-form tls-import');

    const fileBtn = element('button', '', 'dp-field');
    fileBtn.type = 'button';
    const fileIcon = element('span', '', 'dp-field-icon');
    fileIcon.innerHTML = UPLOAD_ICON;
    const fileText = element('span', haText('Choose file'), 'dp-field-text placeholder');
    fileBtn.append(fileIcon, fileText);

    const fileInput = document.createElement('input');
    fileInput.type = 'file';
    fileInput.accept = '.crt,.cer,.pem,.der,application/x-x509-ca-cert,application/x-pem-file';
    fileInput.hidden = true;
    fileBtn.addEventListener('click', () => { if (!pending) fileInput.click(); });

    const issue = element('div');
    issue.setAttribute('role', 'alert');
    issue.hidden = true;
    function clearIssue() { issue.replaceChildren(); issue.hidden = true; }
    function showIssue(msg) { issue.replaceChildren(banner(msg, { error: true })); issue.hidden = false; }

    async function acceptFile(file) {
      if (!file) return;
      pickedBase64 = arrayBufferToBase64(await file.arrayBuffer());
      fileText.textContent = file.name;
      fileText.classList.remove('placeholder');
      fileIcon.classList.add('primary');
      clearIssue();
    }
    fileInput.addEventListener('change', () => {
      const f = fileInput.files?.[0];
      if (f) acceptFile(f);
    });
    fileBtn.addEventListener('dragover', e => e.preventDefault());
    fileBtn.addEventListener('drop', e => {
      e.preventDefault();
      if (!pending && e.dataTransfer?.files?.[0]) acceptFile(e.dataTransfer.files[0]);
    });

    const pemWrap = element('label', '', 'form-field');
    const pemArea = element('textarea', '', 'field');
    pemArea.rows = 5;
    pemArea.autocomplete = 'off';
    pemArea.spellcheck = false;
    pemArea.placeholder = '-----BEGIN CERTIFICATE-----';
    pemWrap.append(element('span', text('CA certificate (PEM)'), 'desc'), pemArea);

    form.append(fileBtn, fileInput, pemWrap, issue);
    shell.body.append(segScroll, lead, form);

    const cancelBtn = element('button', text('Cancel'), 'btn-text');
    cancelBtn.type = 'button';
    cancelBtn.addEventListener('click', () => { if (!pending) shell.close(); });
    const importBtn = element('button', text('Import'), 'btn-primary');
    importBtn.type = 'button';
    importBtn.addEventListener('click', () => form.requestSubmit());
    shell.foot.append(cancelBtn, importBtn);

    function switchMode(next) {
      if (pending) return;
      mode = next;
      const isFile = mode === 'file';
      tabFile.classList.toggle('active', isFile);
      tabPem.classList.toggle('active', !isFile);
      fileBtn.classList.toggle('hidden', !isFile);
      pemWrap.classList.toggle('hidden', isFile);
      leadText.textContent = isFile
        ? text('Select a PEM or DER CA certificate file (.crt, .cer, .pem or .der).')
        : text('Paste one or more PEM CA certificates.');
      clearIssue();
    }
    tabFile.addEventListener('click', () => switchMode('file'));
    tabPem.addEventListener('click', () => switchMode('pem'));
    switchMode('file');

    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      if (pending) return;
      clearIssue();
      let payload;
      if (mode === 'file') {
        if (!pickedBase64) {
          showIssue(haText('Select a certificate file first.'));
          return;
        }
        payload = { certificateBase64: pickedBase64 };
      } else {
        const raw = pemArea.value.trim();
        if (!raw) {
          showIssue(text('This field is required.'));
          return;
        }
        payload = { certificate: raw };
      }
      pending = true;
      tabFile.disabled = tabPem.disabled = fileBtn.disabled = pemArea.disabled = cancelBtn.disabled = importBtn.disabled = true;
      try {
        const res = await cmd('importCaCertificate', payload);
        if (!res?.ok) {
          showIssue(deviceOperationError(res?.error || text('Certificate operation failed.')));
          pending = false;
          tabFile.disabled = tabPem.disabled = fileBtn.disabled = pemArea.disabled = cancelBtn.disabled = importBtn.disabled = false;
          return;
        }
        caInfo = res.data || await command('caCertificates');
        shell.close();
        if (panel.isConnected) paintCaCard();
      } catch (err) {
        showIssue(deviceOperationError(err?.message || text('Certificate operation failed.')));
        pending = false;
        tabFile.disabled = tabPem.disabled = fileBtn.disabled = pemArea.disabled = cancelBtn.disabled = importBtn.disabled = false;
      }
    });
  }

  async function removeCa(ca) {
    const choice = await messageBox({
      title: text('Remove CA certificate'),
      message: text('Remove this CA certificate? Servers signed by this certificate authority will no longer be trusted.'),
      buttons: ['Cancel', 'Remove'],
    });
    if (choice === 'Remove') {
      runCa(async () => {
        caInfo = await command('removeCaCertificate', { fingerprint: ca.fingerprint });
      });
    }
  }

  function paintCaCard() {
    caCard.replaceChildren();
    const list = Array.isArray(caInfo?.authorities) ? caInfo.authorities : [];
    for (const ca of list) {
      const row = element('div', '', 'row device-action-row');
      const infoBox = element('div', '', 'info');
      const subParts = [];
      if (ca.expires) {
        subParts.push(`${text(ca.expired ? 'Expired' : 'Expires')} ${formatDate(ca.expires)}`);
      }
      if (ca.removable === false) {
        subParts.push(text('Managed in Android security settings'));
      }
      infoBox.append(
        element('div', ca.subject || '', 'name'),
        element('div', subParts.join(' · '), 'desc'),
      );
      row.append(infoBox);
      if (ca.removable !== false) {
        const rmBtn = button('Remove', 'btn-ghost', () => removeCa(ca));
        rmBtn.disabled = busy;
        row.append(rmBtn);
      }
      caCard.append(row);
      if (ca.expired) {
        caCard.append(hintRow(text('CA certificate expired. Import a renewed CA certificate.'), { warn: true }));
      }
    }
    caCard.append(actionRow(
      'Import CA certificate',
      'Trust servers on your network signed by your own certificate authority.',
      'Import',
      openCaImport,
    ));
  }

  function paintServerCard() {
    serverCard.replaceChildren();
    if (info) {
      serverCard.append(
        valueRow('Certificate type', text(info.imported ? 'Imported' : 'Self-signed')),
        valueRow('Expires', formatDate(info.expires)),
      );
      if (info.expired) {
        serverCard.append(hintRow(text('Certificate expired. Renew or import a replacement.'), { warn: true }));
      }
      const fingerprint = element('div', '', 'row tls-fingerprint');
      const label = element('div', '', 'info');
      label.append(element('div', text('SHA-256 fingerprint'), 'name'));
      fingerprint.append(label, copyBox(info.fingerprint).el);
      serverCard.append(fingerprint);
    }
    serverCard.append(actionRow('Download public certificate', 'Use this certificate in browsers and streaming clients.', 'Download', download, !info));
    if (!info?.imported) {
      serverCard.append(actionRow('Renew certificate', 'Keep the current private key and update the certificate dates.', 'Renew',
        () => runServer(async () => { info = await command('renewTlsCertificate'); })));
    }
    const canImport = location.protocol === 'https:';
    serverCard.append(
      actionRow('Import certificate', canImport ? 'Use a certificate issued for this device.' : 'Enable HTTPS before importing a private key remotely.', 'Import', openImport, !canImport),
      actionRow('Replace certificate', 'Generate a new private key and self-signed certificate.', 'Replace', replace),
    );
  }

  function paintClientDetails() {
    while (enableRow.nextSibling) enableRow.nextSibling.remove();
    useHaInput = null;
    hostsInput = null;

    if (!currentMtlsEnabled()) return;

    if (!clientInfo?.configured) {
      clientCard.append(actionRow(
        'Import client certificate',
        'Import a PKCS#12 (.p12 or .pfx) or PEM certificate issued for this device.',
        'Import',
        openClientImport,
      ));
      return;
    }

    clientCard.append(
      valueRow('Issued to', clientInfo.subject || ''),
      valueRow('Issued by', clientInfo.issuer || ''),
      valueRow(
        'Expires',
        formatDate(clientInfo.expires),
        clientInfo.expired ? 'var(--error)' : clientInfo.expiringSoon ? 'var(--warn)' : '',
      ),
    );
    if (clientInfo.expired) {
      clientCard.append(hintRow(text('Client certificate expired. Import a renewed certificate to reconnect.'), { warn: true }));
    } else if (clientInfo.expiringSoon) {
      clientCard.append(hintRow(text('Client certificate expires soon. Import a renewed certificate before it expires.'), { warn: true }));
    }
    const clientFp = element('div', '', 'row tls-fingerprint');
    const clientFpLabel = element('div', '', 'info');
    clientFpLabel.append(element('div', text('SHA-256 fingerprint'), 'name'));
    clientFp.append(clientFpLabel, copyBox(clientInfo.fingerprint || '').el);
    clientCard.append(clientFp);

    const useHaRow = element('div', '', 'row');
    const useHaInfo = element('div', '', 'info');
    useHaInfo.append(
      element('div', text('Use for Home Assistant'), 'name'),
      element('div', text('Present this certificate when connecting to Home Assistant over HTTPS.'), 'desc'),
    );
    const useHaLabel = element('label', '', 'switch');
    useHaInput = document.createElement('input');
    useHaInput.type = 'checkbox';
    useHaInput.checked = Boolean(clientInfo.useForHa ?? settingVal('ha.mtls_use_for_ha', true));
    useHaInput.disabled = busy;
    useHaInput.addEventListener('change', async () => {
      const next = useHaInput.checked;
      clientInfo.useForHa = next;
      setCachedSetting('ha.mtls_use_for_ha', next);
      await api('/api/settings', {
        method: 'PATCH',
        body: JSON.stringify({ 'ha.mtls_use_for_ha': next }),
      });
    });
    useHaLabel.append(useHaInput, element('span', '', 'slider'));
    useHaRow.append(useHaInfo, useHaLabel);
    clientCard.append(useHaRow);

    const hostsRow = element('div', '', 'row');
    const hostsInfo = element('div', '', 'info');
    hostsInfo.append(
      element('div', text('Additional hosts'), 'name'),
      element('div', text('Other hosts behind mTLS, such as *.example.com or ma.example.com.'), 'desc'),
    );
    hostsInput = element('input', '', 'field');
    hostsInput.type = 'text';
    hostsInput.placeholder = '*.example.com, ma.example.com';
    hostsInput.autocomplete = 'off';
    hostsInput.spellcheck = false;
    hostsInput.disabled = busy;
    hostsInput.value = clientInfo.additionalHosts ?? settingVal('ha.mtls_hosts', '');
    hostsInput.addEventListener('change', async () => {
      error.replaceChildren();
      const raw = hostsInput.value.trim();
      const resp = await api('/api/settings', {
        method: 'PATCH',
        body: JSON.stringify({ 'ha.mtls_hosts': raw }),
      });
      if (!resp.ok) {
        error.replaceChildren(banner(text('Enter hostnames or wildcard domains such as *.example.com, separated by commas.'), { error: true }));
        return;
      }
      clientInfo.additionalHosts = raw;
      setCachedSetting('ha.mtls_hosts', raw);
    });
    hostsRow.append(hostsInfo, hostsInput);
    clientCard.append(hostsRow);

    clientCard.append(
      actionRow('Replace client certificate', 'Import a renewed or replacement client certificate.', 'Replace', openClientImport),
      actionRow('Remove client certificate', 'Stop presenting a client certificate on outbound connections.', 'Remove', removeClient),
    );
  }

  function paintClientCard() {
    enableInput.disabled = busy;
    enableInput.checked = currentMtlsEnabled();
    paintClientDetails();
  }

  // Sync external setting updates (from the tablet screen or another browser)
  // in place without touching the DOM when our own save echoes back.
  function onSettings(e) {
    if (!panel.isConnected) {
      document.removeEventListener('ks-settings', onSettings);
      return;
    }
    const keys = e.detail || [];
    if (keys.includes('ha.mtls_enabled')) {
      const next = Boolean(settingVal('ha.mtls_enabled', false));
      if (clientInfo.enabled !== next || enableInput.checked !== next) {
        clientInfo.enabled = next;
        enableInput.checked = next;
        paintClientDetails();
      }
    }
    if (keys.includes('ha.mtls_use_for_ha')) {
      const next = Boolean(settingVal('ha.mtls_use_for_ha', true));
      clientInfo.useForHa = next;
      if (useHaInput && useHaInput.checked !== next) {
        useHaInput.checked = next;
      }
    }
    if (keys.includes('ha.mtls_hosts')) {
      const next = String(settingVal('ha.mtls_hosts', ''));
      clientInfo.additionalHosts = next;
      if (hostsInput && document.activeElement !== hostsInput && hostsInput.value !== next) {
        hostsInput.value = next;
      }
    }
  }
  document.addEventListener('ks-settings', onSettings);

  paintServerCard();
  paintClientCard();
  paintCaCard();

  busy = true;
  panel.querySelectorAll('button, input').forEach(node => { node.disabled = true; });
  Promise.all([
    command('tlsCertificate'),
    command('haClientCertificate').catch(() => ({ configured: false })),
    command('caCertificates').catch(() => ({ authorities: [] })),
  ]).then(([srv, cli, cas]) => {
    info = srv;
    clientInfo = cli || { configured: false };
    caInfo = cas || { authorities: [] };
    if (typeof clientInfo.enabled === 'boolean') {
      setCachedSetting('ha.mtls_enabled', clientInfo.enabled);
    }
  }).catch((e) => {
    error.replaceChildren(banner(deviceOperationError(e.message), { error: true }));
  }).finally(() => {
    busy = false;
    if (panel.isConnected) {
      paintServerCard();
      paintClientCard();
      paintCaCard();
    }
  });
}


export function confirmRemoteProtocol(https) {
  const target = new URL(location.href);
  target.protocol = https ? 'https:' : 'http:';
  return new Promise(resolve => {
    const shell = modalShell({ title: text('Change connection protocol'),
      onDismiss: () => finish(false) });
    function finish(confirmed) { shell.close(); resolve(confirmed); }
    const address = copyBox(target.href).el;
    address.classList.add('tls-address');
    shell.body.append(hintRow(text('The current remote connection will close. Reconnect using the address below. You may need to sign in again.')), address);
    shell.foot.append(button('Cancel', 'btn-text', () => finish(false)),
      button('Confirm', 'btn-primary', () => finish(true)));
  });
}

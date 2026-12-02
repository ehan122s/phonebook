<!DOCTYPE html>
<html lang="id">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Admin Jenis Laporan Dinamis — CDK-V</title>
    <style>
        :root { --bg:#f5f8f5; --card:#fff; --text:#18221a; --muted:#5c6b5f; --accent:#245c3a; --border:#d8e2d8; --danger:#b91c1c; }
        * { box-sizing:border-box; margin:0; padding:0; }
        body { font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif; background:var(--bg); color:var(--text); padding:24px; }
        .wrap { max-width:1040px; margin:0 auto; }
        .top { display:flex; justify-content:space-between; align-items:center; flex-wrap:wrap; gap:12px; margin-bottom:20px; }
        h1 { font-size:22px; }
        .muted { color:var(--muted); font-size:13px; }
        .card { background:var(--card); border:1px solid var(--border); border-radius:14px; padding:20px; margin-bottom:16px; }
        .grid { display:grid; grid-template-columns:repeat(auto-fit,minmax(220px,1fr)); gap:12px; margin-bottom:12px; }
        label { display:block; font-size:12px; font-weight:600; margin-bottom:4px; }
        input, select, textarea { width:100%; padding:9px 11px; border:1px solid var(--border); border-radius:8px; font:inherit; font-size:13px; }
        .btn { padding:9px 14px; border-radius:8px; border:0; cursor:pointer; font-weight:600; font-size:13px; background:var(--accent); color:#fff; }
        .btn-outline { background:#fff; color:var(--text); border:1px solid var(--border); }
        .btn-danger { background:var(--danger); color:#fff; }
        .row { display:flex; gap:8px; align-items:center; flex-wrap:wrap; }
        .field-row { border:1px dashed var(--border); border-radius:10px; padding:12px; margin-bottom:10px; background:#fafcfa; }
        .tpl-item { display:flex; justify-content:space-between; align-items:flex-start; gap:12px; padding:12px 0; border-bottom:1px solid var(--border); }
        .tpl-item:last-child { border-bottom:0; }
        .pill { display:inline-block; padding:2px 8px; border-radius:999px; font-size:11px; font-weight:600; background:#e7f3eb; color:var(--accent); }
        .pill.off { background:#fee2e2; color:var(--danger); }
        #statusMsg { margin-bottom:12px; font-size:13px; font-weight:600; }
    </style>
</head>
<body>
<div class="wrap">
    <div class="top">
        <div>
            <h1>Manajemen Jenis Laporan Dinamis (Admin)</h1>
            <p class="muted">Kelola jenis laporan & konfigurasi field formulir untuk aplikasi Flutter Phonebook.</p>
        </div>
        <button class="btn btn-outline" id="logoutBtn" style="display:none;" onclick="logoutAdmin()">Keluar Admin</button>
    </div>

    <div id="statusMsg"></div>

    <div id="loginBox" class="card">
        <h2 style="font-size:16px; margin-bottom:10px;">Login Admin</h2>
        <div class="grid">
            <div><label>Email Admin</label><input id="loginEmail" type="email" placeholder="admin@kehutanan.go.id"></div>
            <div><label>Password</label><input id="loginPassword" type="password" placeholder="Password"></div>
        </div>
        <button class="btn" onclick="loginAdmin()">Masuk</button>
    </div>

    <div id="adminPanel" style="display:none;">
        <div class="card">
            <h2 style="font-size:16px; margin-bottom:12px;" id="formHeading">Tambah Jenis Laporan Baru</h2>
            <input type="hidden" id="editId">
            <div class="grid">
                <div><label>Nama Jenis Laporan *</label><input id="tplName" placeholder="Mis. Laporan Monitoring"></div>
                <div><label>Kategori *</label><input id="tplCategory" value="Monitoring & Evaluasi"></div>
                <div><label>Judul Default</label><input id="tplDefaultTitle" placeholder="Opsional"></div>
                <div><label>Status</label><select id="tplActive"><option value="1">Aktif</option><option value="0">Nonaktif</option></select></div>
            </div>
            <div style="margin-bottom:12px;">
                <label>Deskripsi</label>
                <textarea id="tplDesc" rows="2" placeholder="Deskripsi singkat jenis laporan"></textarea>
            </div>
            <div class="row" style="margin-bottom:12px;">
                <label style="display:flex;align-items:center;gap:6px;"><input type="checkbox" id="tplReqPhoto" checked style="width:auto;"> Wajib Foto</label>
                <label style="display:flex;align-items:center;gap:6px;"><input type="checkbox" id="tplReqLoc" checked style="width:auto;"> Wajib Lokasi</label>
            </div>

            <div class="top" style="margin-bottom:8px;">
                <strong style="font-size:14px;">Daftar Field Formulir</strong>
                <button type="button" class="btn btn-outline" onclick="addFieldRow()">+ Tambah Field</button>
            </div>
            <div id="fieldsContainer"></div>

            <div class="row" style="margin-top:12px;">
                <button class="btn" onclick="saveTemplate()">Simpan Jenis Laporan</button>
                <button class="btn btn-outline" onclick="resetForm()">Reset</button>
            </div>
        </div>

        <div class="card">
            <div class="top" style="margin-bottom:8px;">
                <h2 style="font-size:16px;">Daftar Jenis Laporan di Server</h2>
                <button class="btn btn-outline" onclick="loadTemplates()">Muat Ulang</button>
            </div>
            <div id="templatesList">Memuat...</div>
        </div>
    </div>
</div>

<script>
const TOKEN_KEY = 'phonebook_admin_web_token';
const FIELD_TYPES = [
    ['text', 'Teks Singkat'], ['textarea', 'Teks Panjang'], ['number', 'Angka'],
    ['date', 'Tanggal'], ['time', 'Waktu'], ['dropdown', 'Dropdown / Pilihan'],
    ['checkbox', 'Checkbox'], ['location', 'Lokasi'], ['photo', 'Foto'], ['file', 'File Dokumen']
];
let cachedTemplates = [];

function getToken() { return localStorage.getItem(TOKEN_KEY) || ''; }
function setStatus(msg, isErr = false) {
    const el = document.getElementById('statusMsg');
    el.style.color = isErr ? '#b91c1c' : '#245c3a';
    el.textContent = msg;
}

async function loginAdmin() {
    const email = document.getElementById('loginEmail').value.trim();
    const password = document.getElementById('loginPassword').value;
    const res = await fetch('/api/login', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
        body: JSON.stringify({ email, password })
    });
    const data = await res.json();
    if (!res.ok || !data.token) {
        setStatus(data.message || 'Login gagal', true);
        return;
    }
    if ((data.user?.role || '').toLowerCase() !== 'admin') {
        setStatus('Akun ini bukan administrator.', true);
        return;
    }
    localStorage.setItem(TOKEN_KEY, data.token);
    initPanel();
}

function logoutAdmin() {
    localStorage.removeItem(TOKEN_KEY);
    document.getElementById('loginBox').style.display = 'block';
    document.getElementById('adminPanel').style.display = 'none';
    document.getElementById('logoutBtn').style.display = 'none';
}

function initPanel() {
    if (!getToken()) return;
    document.getElementById('loginBox').style.display = 'none';
    document.getElementById('adminPanel').style.display = 'block';
    document.getElementById('logoutBtn').style.display = 'inline-block';
    if (!document.getElementById('fieldsContainer').children.length) addFieldRow();
    loadTemplates();
}

function addFieldRow(f = {}) {
    const wrap = document.getElementById('fieldsContainer');
    const div = document.createElement('div');
    div.className = 'field-row';
    const opts = Array.isArray(f.options) ? f.options.join(', ') : '';
    const typeOptions = FIELD_TYPES.map(([val, lbl]) =>
        `<option value="${val}" ${f.type === val ? 'selected' : ''}>${lbl}</option>`
    ).join('');
    div.innerHTML = `
        <div class="grid">
            <div><label>Label Field *</label><input class="f-label" value="${(f.label || '').replace(/"/g, '&quot;')}" placeholder="Mis. Hasil Monitoring"></div>
            <div><label>Nama/ID Field</label><input class="f-id" value="${(f.id || f.name || '').replace(/"/g, '&quot;')}" placeholder="Otomatis dari label"></div>
            <div><label>Jenis Input</label><select class="f-type">${typeOptions}</select></div>
            <div><label>Placeholder</label><input class="f-ph" value="${(f.placeholder || '').replace(/"/g, '&quot;')}"></div>
        </div>
        <div class="grid">
            <div><label>Opsi Dropdown (pisah koma)</label><input class="f-opts" value="${opts.replace(/"/g, '&quot;')}" placeholder="Baik, Cukup, Kurang"></div>
            <div><label>Urutan</label><input class="f-order" type="number" value="${f.order || (wrap.children.length + 1)}"></div>
            <div class="row" style="padding-top:18px;">
                <label style="display:flex;align-items:center;gap:5px;"><input type="checkbox" class="f-req" ${f.required !== false ? 'checked' : ''} style="width:auto;"> Wajib</label>
                <label style="display:flex;align-items:center;gap:5px;"><input type="checkbox" class="f-act" ${f.is_active !== false ? 'checked' : ''} style="width:auto;"> Aktif</label>
                <button type="button" class="btn btn-danger" onclick="this.closest('.field-row').remove()">Hapus</button>
            </div>
        </div>
    `;
    wrap.appendChild(div);
}

function collectFields() {
    return Array.from(document.querySelectorAll('#fieldsContainer .field-row')).map((row, idx) => ({
        id: row.querySelector('.f-id').value.trim(),
        label: row.querySelector('.f-label').value.trim(),
        type: row.querySelector('.f-type').value,
        placeholder: row.querySelector('.f-ph').value.trim(),
        options: row.querySelector('.f-opts').value.split(',').map(s => s.trim()).filter(Boolean),
        order: parseInt(row.querySelector('.f-order').value || (idx + 1), 10),
        required: row.querySelector('.f-req').checked,
        is_active: row.querySelector('.f-act').checked,
    })).filter(f => f.label);
}

async function loadTemplates() {
    const res = await fetch('/api/admin/report-templates?include_inactive=1', {
        headers: { 'Accept': 'application/json', 'Authorization': 'Bearer ' + getToken() }
    });
    const data = await res.json();
    if (!res.ok) {
        if (res.status === 401 || res.status === 403) logoutAdmin();
        setStatus(data.message || 'Gagal memuat jenis laporan', true);
        return;
    }
    cachedTemplates = data.data || [];
    const list = document.getElementById('templatesList');
    list.innerHTML = cachedTemplates.map(t => `
        <div class="tpl-item">
            <div>
                <strong>${t.name}</strong> <span class="pill ${t.is_active ? '' : 'off'}">${t.is_active ? 'Aktif' : 'Nonaktif'}</span>
                <div class="muted">${t.category} • ${(t.fields_config || []).length} field • ${t.reports_count || 0} laporan</div>
                <div class="muted">${t.description || ''}</div>
            </div>
            <div class="row">
                <button class="btn btn-outline" onclick="editTemplate(${t.id})">Edit</button>
                <button class="btn btn-outline" onclick="toggleActive(${t.id}, ${!t.is_active})">${t.is_active ? 'Nonaktifkan' : 'Aktifkan'}</button>
                <button class="btn btn-danger" onclick="deleteTemplate(${t.id})">Hapus</button>
            </div>
        </div>
    `).join('') || '<p class="muted">Belum ada jenis laporan.</p>';
}

function editTemplate(id) {
    const t = cachedTemplates.find(x => x.id === id);
    if (!t) return;
    document.getElementById('formHeading').textContent = 'Edit Jenis Laporan: ' + t.name;
    document.getElementById('editId').value = t.id;
    document.getElementById('tplName').value = t.name || '';
    document.getElementById('tplCategory').value = t.category || '';
    document.getElementById('tplDefaultTitle').value = t.default_title || '';
    document.getElementById('tplDesc').value = t.description || '';
    document.getElementById('tplActive').value = t.is_active ? '1' : '0';
    document.getElementById('tplReqPhoto').checked = !!t.require_photo;
    document.getElementById('tplReqLoc').checked = !!t.require_location;
    document.getElementById('fieldsContainer').innerHTML = '';
    (t.fields_config || []).forEach(addFieldRow);
    window.scrollTo({ top: 0, behavior: 'smooth' });
}

function resetForm() {
    document.getElementById('formHeading').textContent = 'Tambah Jenis Laporan Baru';
    document.getElementById('editId').value = '';
    document.getElementById('tplName').value = '';
    document.getElementById('tplDefaultTitle').value = '';
    document.getElementById('tplDesc').value = '';
    document.getElementById('fieldsContainer').innerHTML = '';
    addFieldRow();
}

async function saveTemplate() {
    const id = document.getElementById('editId').value;
    const payload = {
        name: document.getElementById('tplName').value.trim(),
        category: document.getElementById('tplCategory').value.trim(),
        default_title: document.getElementById('tplDefaultTitle').value.trim(),
        description: document.getElementById('tplDesc').value.trim(),
        is_active: document.getElementById('tplActive').value === '1',
        require_photo: document.getElementById('tplReqPhoto').checked,
        require_location: document.getElementById('tplReqLoc').checked,
        fields_config: collectFields(),
    };
    const url = id ? `/api/report-templates/${id}` : '/api/report-templates';
    const res = await fetch(url, {
        method: id ? 'PUT' : 'POST',
        headers: { 'Content-Type': 'application/json', 'Accept': 'application/json', 'Authorization': 'Bearer ' + getToken() },
        body: JSON.stringify(payload)
    });
    const data = await res.json();
    if (!res.ok) {
        setStatus(data.message || 'Gagal menyimpan jenis laporan', true);
        return;
    }
    setStatus(data.message || 'Berhasil disimpan');
    resetForm();
    loadTemplates();
}

async function toggleActive(id, nextState) {
    const res = await fetch(`/api/report-templates/${id}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json', 'Accept': 'application/json', 'Authorization': 'Bearer ' + getToken() },
        body: JSON.stringify({ is_active: nextState })
    });
    const data = await res.json();
    setStatus(data.message || '', !res.ok);
    loadTemplates();
}

async function deleteTemplate(id) {
    if (!confirm('Hapus atau nonaktifkan jenis laporan ini?')) return;
    const res = await fetch(`/api/report-templates/${id}`, {
        method: 'DELETE',
        headers: { 'Accept': 'application/json', 'Authorization': 'Bearer ' + getToken() }
    });
    const data = await res.json();
    setStatus(data.message || '', !res.ok);
    loadTemplates();
}

initPanel();
</script>
</body>
</html>

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../services/kth_service.dart';

class KthFormPage extends StatefulWidget {
  final Map<String, dynamic>? existing;

  const KthFormPage({super.key, this.existing});

  @override
  State<KthFormPage> createState() => _KthFormPageState();
}

class _KthFormPageState extends State<KthFormPage> {
  static const Color _primary = Color(0xFF245C3A);
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _namaCtrl;
  late final TextEditingController _kodeCtrl;
  late final TextEditingController _tahunCtrl;
  late final TextEditingController _kategoriCtrl;

  late final TextEditingController _ketuaCtrl;
  late final TextEditingController _sekretarisCtrl;
  late final TextEditingController _bendaharaCtrl;
  late final TextEditingController _jumlahAnggotaCtrl;
  late final TextEditingController _anggotaCtrl;

  late final TextEditingController _provinsiCtrl;
  late final TextEditingController _kabupatenCtrl;
  late final TextEditingController _kecamatanCtrl;
  late final TextEditingController _desaCtrl;
  late final TextEditingController _alamatCtrl;
  late final TextEditingController _latCtrl;
  late final TextEditingController _lngCtrl;

  late final TextEditingController _bidangCtrl;
  late final TextEditingController _usahaCtrl;
  late final TextEditingController _potensiCtrl;
  late final TextEditingController _luasCtrl;
  late final TextEditingController _deskripsiCtrl;
  late final TextEditingController _catatanCtrl;

  late final TextEditingController _nomorLegalCtrl;
  late final TextEditingController _tglTerbitCtrl;
  late final TextEditingController _instansiCtrl;

  String _statusKth = 'aktif';
  String _statusLegalitas = 'belum_lengkap';
  bool _isSaving = false;
  bool _isGettingGps = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? <String, dynamic>{};
    String str(String key, [String fallback = '']) =>
        (e[key] ?? fallback).toString();

    _namaCtrl = TextEditingController(text: str('nama_kth'));
    _kodeCtrl = TextEditingController(text: str('kode_kth'));
    _tahunCtrl = TextEditingController(text: str('tahun_pembentukan'));
    _kategoriCtrl = TextEditingController(text: str('kategori_kelompok'));
    _statusKth = str('status_kth', 'aktif').isNotEmpty ? str('status_kth', 'aktif') : 'aktif';

    _ketuaCtrl = TextEditingController(text: str('ketua'));
    _sekretarisCtrl = TextEditingController(text: str('sekretaris'));
    _bendaharaCtrl = TextEditingController(text: str('bendahara'));
    _jumlahAnggotaCtrl = TextEditingController(text: str('jumlah_anggota'));
    final rawAnggota = e['daftar_anggota'] is List
        ? (e['daftar_anggota'] as List).map((x) => x.toString()).join(', ')
        : '';
    _anggotaCtrl = TextEditingController(text: rawAnggota);

    _provinsiCtrl = TextEditingController(text: str('provinsi', 'Jawa Barat'));
    _kabupatenCtrl = TextEditingController(text: str('kabupaten_kota', 'Garut'));
    _kecamatanCtrl = TextEditingController(text: str('kecamatan'));
    _desaCtrl = TextEditingController(text: str('desa_kelurahan'));
    _alamatCtrl = TextEditingController(text: str('alamat_lengkap'));
    _latCtrl = TextEditingController(text: str('latitude'));
    _lngCtrl = TextEditingController(text: str('longitude'));

    _bidangCtrl = TextEditingController(text: str('bidang_kegiatan'));
    _usahaCtrl = TextEditingController(text: str('jenis_usaha'));
    _potensiCtrl = TextEditingController(text: str('potensi_kelompok'));
    _luasCtrl = TextEditingController(text: str('luas_wilayah'));
    _deskripsiCtrl = TextEditingController(text: str('deskripsi_kegiatan'));
    _catatanCtrl = TextEditingController(text: str('catatan_tambahan'));

    _nomorLegalCtrl = TextEditingController(text: str('nomor_legalitas'));
    _tglTerbitCtrl = TextEditingController(text: str('tanggal_penerbitan'));
    _instansiCtrl = TextEditingController(text: str('instansi_penerbit'));
    _statusLegalitas = str('status_legalitas', 'belum_lengkap').isNotEmpty
        ? str('status_legalitas', 'belum_lengkap')
        : 'belum_lengkap';
  }

  @override
  void dispose() {
    for (final c in [
      _namaCtrl, _kodeCtrl, _tahunCtrl, _kategoriCtrl,
      _ketuaCtrl, _sekretarisCtrl, _bendaharaCtrl, _jumlahAnggotaCtrl, _anggotaCtrl,
      _provinsiCtrl, _kabupatenCtrl, _kecamatanCtrl, _desaCtrl, _alamatCtrl, _latCtrl, _lngCtrl,
      _bidangCtrl, _usahaCtrl, _potensiCtrl, _luasCtrl, _deskripsiCtrl, _catatanCtrl,
      _nomorLegalCtrl, _tglTerbitCtrl, _instansiCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final initial = DateTime.tryParse(_tglTerbitCtrl.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1990),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        _tglTerbitCtrl.text =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _captureGps() async {
    setState(() => _isGettingGps = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw Exception('Izin lokasi ditolak.');
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      ).timeout(const Duration(seconds: 12));
      if (!mounted) return;
      setState(() {
        _latCtrl.text = pos.latitude.toStringAsFixed(7);
        _lngCtrl.text = pos.longitude.toStringAsFixed(7);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengambil koordinat GPS: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isGettingGps = false);
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isSaving = true);
    try {
      String? opt(TextEditingController c) =>
          c.text.trim().isEmpty ? null : c.text.trim();

      final anggotaList = _anggotaCtrl.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      final payload = <String, dynamic>{
        'nama_kth': _namaCtrl.text.trim(),
        'kode_kth': opt(_kodeCtrl),
        'tahun_pembentukan': int.tryParse(_tahunCtrl.text.trim()),
        'status_kth': _statusKth,
        'kategori_kelompok': opt(_kategoriCtrl),
        'ketua': opt(_ketuaCtrl),
        'sekretaris': opt(_sekretarisCtrl),
        'bendahara': opt(_bendaharaCtrl),
        'jumlah_anggota': int.tryParse(_jumlahAnggotaCtrl.text.trim()),
        if (anggotaList.isNotEmpty) 'daftar_anggota': anggotaList,
        'provinsi': opt(_provinsiCtrl),
        'kabupaten_kota': opt(_kabupatenCtrl),
        'kecamatan': opt(_kecamatanCtrl),
        'desa_kelurahan': opt(_desaCtrl),
        'alamat_lengkap': opt(_alamatCtrl),
        'latitude': double.tryParse(_latCtrl.text.trim()),
        'longitude': double.tryParse(_lngCtrl.text.trim()),
        'bidang_kegiatan': opt(_bidangCtrl),
        'jenis_usaha': opt(_usahaCtrl),
        'potensi_kelompok': opt(_potensiCtrl),
        'luas_wilayah': double.tryParse(_luasCtrl.text.trim()),
        'satuan_luas': 'Ha',
        'deskripsi_kegiatan': opt(_deskripsiCtrl),
        'catatan_tambahan': opt(_catatanCtrl),
        'nomor_legalitas': opt(_nomorLegalCtrl),
        'tanggal_penerbitan': opt(_tglTerbitCtrl),
        'instansi_penerbit': opt(_instansiCtrl),
        'status_legalitas': _statusLegalitas,
      };

      final id = widget.existing?['id'] != null
          ? int.tryParse(widget.existing!['id'].toString())
          : null;
      final localId = widget.existing?['local_id'] != null
          ? int.tryParse(widget.existing!['local_id'].toString())
          : null;

      final saved = await KthService.saveKth(payload, id: id, localId: localId);
      if (!mounted) return;
      Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _sectionCard(String title, IconData icon, List<Widget> children) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      elevation: 0,
      color: isDark ? const Color(0xFF1E2822) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFE1EAE0),
        ),
      ),
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: _primary, size: 20),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: ctrl,
        maxLines: maxLines,
        keyboardType: keyboardType,
        validator: validator,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          isDense: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEditing = widget.existing != null;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121814) : const Color(0xFFF7F9F6),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E2822) : _primary,
        foregroundColor: Colors.white,
        title: Text(
          isEditing ? 'Edit Data KTH' : 'Tambah Data KTH',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _sectionCard('A. Identitas KTH', Icons.groups_rounded, [
              _field(
                _namaCtrl,
                'Nama Kelompok Tani Hutan *',
                hint: 'Contoh: KTH Bina Mandiri',
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Nama KTH wajib diisi' : null,
              ),
              Row(
                children: [
                  Expanded(child: _field(_kodeCtrl, 'Kode / Nomor KTH', hint: 'KTH-001')),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _field(
                      _tahunCtrl,
                      'Tahun Pembentukan',
                      hint: '2022',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: DropdownButtonFormField<String>(
                        initialValue: _statusKth,
                        decoration: InputDecoration(
                          labelText: 'Status KTH',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'aktif', child: Text('Aktif')),
                          DropdownMenuItem(value: 'pembinaan', child: Text('Dalam Pembinaan')),
                          DropdownMenuItem(value: 'nonaktif', child: Text('Nonaktif')),
                        ],
                        onChanged: (v) => setState(() => _statusKth = v ?? 'aktif'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _field(_kategoriCtrl, 'Jenis / Kelas Kelompok', hint: 'Pemula / Madya / Utama'),
                  ),
                ],
              ),
            ]),
            _sectionCard('B. Pengurus & Anggota', Icons.badge_outlined, [
              _field(_ketuaCtrl, 'Nama Ketua KTH'),
              Row(
                children: [
                  Expanded(child: _field(_sekretarisCtrl, 'Sekretaris')),
                  const SizedBox(width: 10),
                  Expanded(child: _field(_bendaharaCtrl, 'Bendahara')),
                ],
              ),
              _field(
                _jumlahAnggotaCtrl,
                'Jumlah Anggota',
                keyboardType: TextInputType.number,
              ),
              _field(
                _anggotaCtrl,
                'Daftar Anggota (pisahkan dengan koma)',
                hint: 'Asep, Budi, Candra',
                maxLines: 2,
              ),
            ]),
            _sectionCard('C. Informasi Wilayah', Icons.location_on_outlined, [
              Row(
                children: [
                  Expanded(child: _field(_provinsiCtrl, 'Provinsi')),
                  const SizedBox(width: 10),
                  Expanded(child: _field(_kabupatenCtrl, 'Kabupaten / Kota')),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _field(_kecamatanCtrl, 'Kecamatan')),
                  const SizedBox(width: 10),
                  Expanded(child: _field(_desaCtrl, 'Desa / Kelurahan')),
                ],
              ),
              _field(_alamatCtrl, 'Alamat Lengkap', maxLines: 2),
              Row(
                children: [
                  Expanded(
                    child: _field(_latCtrl, 'Latitude', keyboardType: TextInputType.number),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _field(_lngCtrl, 'Longitude', keyboardType: TextInputType.number),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: IconButton.filled(
                      onPressed: _isGettingGps ? null : _captureGps,
                      style: IconButton.styleFrom(backgroundColor: _primary),
                      tooltip: 'Ambil GPS',
                      icon: _isGettingGps
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.my_location_rounded, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ]),
            _sectionCard('D. Informasi Kegiatan & Potensi', Icons.park_outlined, [
              _field(_bidangCtrl, 'Bidang Kegiatan KTH', hint: 'Agroforestri / Madu Hutan / Pembibitan'),
              Row(
                children: [
                  Expanded(child: _field(_usahaCtrl, 'Jenis Usaha')),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _field(
                      _luasCtrl,
                      'Luas Wilayah (Ha)',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              _field(_potensiCtrl, 'Potensi Kelompok', maxLines: 2),
              _field(_deskripsiCtrl, 'Deskripsi Kegiatan', maxLines: 3),
              _field(_catatanCtrl, 'Catatan Tambahan', maxLines: 2),
            ]),
            _sectionCard('E. Administrasi Legalitas', Icons.verified_outlined, [
              _field(_nomorLegalCtrl, 'Nomor Legalitas / Sertifikat (opsional)'),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: _pickDate,
                      child: IgnorePointer(
                        child: _field(_tglTerbitCtrl, 'Tanggal Penerbitan (YYYY-MM-DD)'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: DropdownButtonFormField<String>(
                        initialValue: _statusLegalitas,
                        decoration: InputDecoration(
                          labelText: 'Status Legalitas',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'belum_lengkap', child: Text('Belum Lengkap')),
                          DropdownMenuItem(value: 'dalam_proses', child: Text('Dalam Proses')),
                          DropdownMenuItem(value: 'lengkap', child: Text('Lengkap')),
                        ],
                        onChanged: (v) => setState(() => _statusLegalitas = v ?? 'belum_lengkap'),
                      ),
                    ),
                  ),
                ],
              ),
              _field(_instansiCtrl, 'Instansi Penerbit'),
            ]),
            const SizedBox(height: 8),
            SizedBox(
              height: 50,
              child: ElevatedButton.icon(
                onPressed: _isSaving ? null : _submit,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.save_rounded),
                label: Text(
                  _isSaving
                      ? 'Menyimpan...'
                      : (isEditing ? 'Simpan Perubahan KTH' : 'Simpan Data KTH'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Category;
use App\Models\Kth;
use App\Models\Material;
use App\Models\Report;
use App\Models\Schedule;
use App\Models\User;
use Illuminate\Support\Carbon;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\Rule;

class UserController extends Controller
{
    private function ensureAdmin(Request $request)
    {
        $user = $request->user();
        if (!$user || strtolower((string) $user->role) !== 'admin') {
            return response()->json([
                'success' => false,
                'message' => 'Akses ditolak. Fitur ini khusus untuk Administrator.',
            ], 403);
        }
        return null;
    }

    private function formatUser(User $user): array
    {
        return [
            'id' => (string) $user->id,
            'nip' => (string) ($user->nip ?? ''),
            'name' => (string) $user->name,
            'email' => (string) $user->email,
            'whatsapp' => (string) ($user->whatsapp_number ?? ''),
            'phone' => (string) ($user->whatsapp_number ?? ''),
            'employment_status' => (string) ($user->employment_status ?? 'Non-ASN'),
            'jabatan' => (string) ($user->jabatan ?? ''),
            'position' => (string) ($user->jabatan ?? ''),
            'wilayah' => (string) ($user->wilayah ?? 'CDK Wilayah Garut'),
            'work_unit' => (string) ($user->wilayah ?? 'CDK Wilayah Garut'),
            'rank_grade' => (string) ($user->rank_grade ?? ''),
            'role' => (string) ($user->role ?? 'user'),
            'status' => (string) ($user->status ?? 'Aktif'),
            'avatar' => (string) ($user->avatar ?? ''),
            'avatar_url' => (string) ($user->avatar ?? ''),
            'address' => (string) ($user->address ?? ''),
            'created_at' => $user->created_at?->toIso8601String(),
            'updated_at' => $user->updated_at?->toIso8601String(),
        ];
    }

    private function validationMessages(): array
    {
        return [
            'name.required' => 'Nama lengkap wajib diisi.',
            'email.required' => 'Email wajib diisi.',
            'email.email' => 'Format email tidak valid.',
            'email.unique' => 'Email sudah terdaftar pada akun lain.',
            'password.required' => 'Password wajib diisi.',
            'password.min' => 'Password minimal terdiri dari 6 karakter.',
            'password.confirmed' => 'Konfirmasi password tidak cocok.',
            'status.in' => 'Status hanya boleh bernilai Aktif atau Nonaktif.',
        ];
    }

    public function index(Request $request)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $query = User::query();
        if ($request->filled('search')) {
            $search = strtolower(trim((string) $request->query('search')));
            $pattern = "%{$search}%";
            $query->where(function ($sub) use ($pattern) {
                $sub->whereRaw('LOWER(name) LIKE ?', [$pattern])
                    ->orWhereRaw('LOWER(email) LIKE ?', [$pattern])
                    ->orWhereRaw('LOWER(COALESCE(nip, \'\')) LIKE ?', [$pattern])
                    ->orWhereRaw('LOWER(COALESCE(wilayah, \'\')) LIKE ?', [$pattern]);
            });
        }
        if ($request->filled('role') && strtolower((string) $request->query('role')) !== 'semua') {
            $roleFilter = strtolower(trim((string) $request->query('role')));
            if ($roleFilter === 'user') {
                $query->whereRaw("LOWER(COALESCE(role, 'user')) != ?", ['admin']);
            } else {
                $query->whereRaw('LOWER(role) = ?', [$roleFilter]);
            }
        }
        if ($request->filled('status') && strtolower((string) $request->query('status')) !== 'semua') {
            $query->where('status', $request->query('status'));
        }

        $perPage = max(1, min((int) $request->query('per_page', 50), 100));
        $paginated = $query->orderByDesc('id')->paginate($perPage);

        return response()->json([
            'success' => true,
            'message' => 'Daftar pengguna berhasil dimuat',
            'data' => collect($paginated->items())->map(fn (User $u) => $this->formatUser($u))->values(),
            'meta' => [
                'current_page' => $paginated->currentPage(),
                'last_page' => $paginated->lastPage(),
                'per_page' => $paginated->perPage(),
                'total' => $paginated->total(),
            ],
        ]);
    }

    public function store(Request $request)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $validated = $request->validate([
            'name' => 'required|string|max:255',
            'email' => 'required|email|max:255|unique:users,email',
            'password' => 'required|string|min:6|max:100|confirmed',
            'nip' => 'nullable|string|max:50',
            'jabatan' => 'nullable|string|max:150',
            'whatsapp' => 'nullable|string|max:25',
            'wilayah' => 'nullable|string|max:150',
            'role' => 'nullable|string|max:50',
            'status' => 'nullable|in:Aktif,Nonaktif',
        ], $this->validationMessages());

        $email = strtolower(trim($validated['email']));
        if (User::whereRaw('LOWER(email) = ?', [$email])->exists()) {
            return response()->json([
                'success' => false,
                'message' => 'Email sudah terdaftar pada akun lain.',
                'errors' => ['email' => ['Email sudah terdaftar pada akun lain.']],
            ], 422);
        }

        $normalizedRole = strtolower(trim((string) ($validated['role'] ?? 'user'))) === 'admin'
            ? 'admin'
            : 'user';

        $user = User::create([
            'name' => trim($validated['name']),
            'email' => $email,
            'password' => Hash::make($validated['password']),
            'nip' => trim((string) ($validated['nip'] ?? '')),
            'jabatan' => trim((string) ($validated['jabatan'] ?? '')),
            'whatsapp_number' => trim((string) ($validated['whatsapp'] ?? '')),
            'wilayah' => trim((string) ($validated['wilayah'] ?? 'CDK Wilayah Garut')),
            'role' => $normalizedRole,
            'status' => $validated['status'] ?? 'Aktif',
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Pengguna berhasil ditambahkan',
            'data' => $this->formatUser($user),
        ], 201);
    }

    public function update(Request $request, $id)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $user = User::find($id);
        if (!$user) {
            return response()->json([
                'success' => false,
                'message' => 'Pengguna tidak ditemukan',
            ], 404);
        }

        $validated = $request->validate([
            'name' => 'sometimes|required|string|max:255',
            'email' => ['sometimes', 'required', 'email', 'max:255', Rule::unique('users', 'email')->ignore($user->id)],
            'password' => 'nullable|string|min:6|max:100|confirmed',
            'nip' => 'nullable|string|max:50',
            'jabatan' => 'nullable|string|max:150',
            'whatsapp' => 'nullable|string|max:25',
            'wilayah' => 'nullable|string|max:150',
            'role' => 'nullable|string|max:50',
            'status' => 'nullable|in:Aktif,Nonaktif',
        ], $this->validationMessages());

        if ($user->id === $request->user()->id) {
            if (isset($validated['status']) && $validated['status'] !== 'Aktif') {
                return response()->json([
                    'success' => false,
                    'message' => 'Anda tidak dapat menonaktifkan akun admin yang sedang digunakan.',
                ], 422);
            }
            if (isset($validated['role']) && strtolower($validated['role']) !== 'admin') {
                return response()->json([
                    'success' => false,
                    'message' => 'Anda tidak dapat mengubah peran akun admin yang sedang digunakan.',
                ], 422);
            }
        }

        $newEmail = array_key_exists('email', $validated) ? strtolower(trim($validated['email'])) : $user->email;
        if ($newEmail !== strtolower((string) $user->email) &&
            User::whereRaw('LOWER(email) = ?', [$newEmail])->where('id', '!=', $user->id)->exists()) {
            return response()->json([
                'success' => false,
                'message' => 'Email sudah terdaftar pada akun lain.',
                'errors' => ['email' => ['Email sudah terdaftar pada akun lain.']],
            ], 422);
        }

        $normalizedRole = array_key_exists('role', $validated)
            ? (strtolower(trim((string) $validated['role'])) === 'admin' ? 'admin' : 'user')
            : $user->role;

        $updateData = [
            'name' => array_key_exists('name', $validated) ? trim($validated['name']) : $user->name,
            'email' => $newEmail,
            'nip' => array_key_exists('nip', $validated) ? trim((string) $validated['nip']) : $user->nip,
            'jabatan' => array_key_exists('jabatan', $validated) ? trim((string) $validated['jabatan']) : $user->jabatan,
            'whatsapp_number' => array_key_exists('whatsapp', $validated) ? trim((string) $validated['whatsapp']) : $user->whatsapp_number,
            'wilayah' => array_key_exists('wilayah', $validated) ? trim((string) $validated['wilayah']) : $user->wilayah,
            'role' => $normalizedRole,
            'status' => $validated['status'] ?? $user->status,
        ];

        if (!empty($validated['password'])) {
            $updateData['password'] = Hash::make($validated['password']);
        }

        $user->update($updateData);

        if (($updateData['status'] ?? $user->status) === 'Nonaktif') {
            $user->tokens()->delete();
        }

        return response()->json([
            'success' => true,
            'message' => !empty($validated['password'])
                ? 'Data dan password pengguna berhasil diperbarui'
                : 'Data pengguna berhasil diperbarui',
            'data' => $this->formatUser($user->fresh()),
        ]);
    }

    public function destroy(Request $request, $id)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $user = User::find($id);
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Pengguna tidak ditemukan'], 404);
        }
        if ($user->id === $request->user()->id) {
            return response()->json([
                'success' => false,
                'message' => 'Anda tidak dapat menghapus akun admin yang sedang login.',
            ], 422);
        }

        $reportCount = 0;
        $scheduleCount = 0;
        $materialCount = 0;
        try {
            $reportCount = $user->reports()->count();
        } catch (\Throwable $e) {
            $reportCount = 0;
        }
        try {
            $scheduleCount = $user->schedules()->count();
        } catch (\Throwable $e) {
            $scheduleCount = 0;
        }
        try {
            $materialCount = $user->materials()->count();
        } catch (\Throwable $e) {
            $materialCount = 0;
        }

        if ($reportCount > 0 || $scheduleCount > 0 || $materialCount > 0) {
            $relations = [];
            if ($reportCount > 0) {
                $relations[] = "{$reportCount} laporan";
            }
            if ($scheduleCount > 0) {
                $relations[] = "{$scheduleCount} jadwal";
            }
            if ($materialCount > 0) {
                $relations[] = "{$materialCount} materi";
            }

            $user->update(['status' => 'Nonaktif']);
            $user->tokens()->delete();

            return response()->json([
                'success' => true,
                'deactivated' => true,
                'message' => 'Akun memiliki relasi data (' . implode(', ', $relations) . '). Status akun diubah menjadi Nonaktif agar data tetap aman.',
                'data' => $this->formatUser($user->fresh()),
            ]);
        }

        $user->tokens()->delete();
        $user->delete();

        return response()->json([
            'success' => true,
            'deactivated' => false,
            'message' => 'Pengguna berhasil dihapus dari database',
        ]);
    }

    public function monitoring(Request $request)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $validated = $request->validate([
            'date_from' => 'nullable|date_format:Y-m-d',
            'date_to' => 'nullable|date_format:Y-m-d',
            'compare_from' => 'nullable|date_format:Y-m-d',
            'compare_to' => 'nullable|date_format:Y-m-d',
        ]);

        $totalUsers = 0;
        $activeUsers = 0;
        try {
            $totalUsers = User::count();
            $activeUsers = User::where('status', 'Aktif')->count();
        } catch (\Throwable $e) {
            $totalUsers = 0;
            $activeUsers = 0;
        }

        $totalMaterials = 0;
        try {
            $materialModel = new Material();
            $materialConnection = $materialModel->getConnectionName() ?: config('database.default');
            if (Schema::connection($materialConnection)->hasTable($materialModel->getTable())) {
                $totalMaterials = Material::count();
            }
        } catch (\Throwable $e) {
            $totalMaterials = 0;
        }

        $totalSchedules = 0;
        try {
            $scheduleModel = new Schedule();
            $scheduleConnection = $scheduleModel->getConnectionName() ?: config('database.default');
            if (Schema::connection($scheduleConnection)->hasTable($scheduleModel->getTable())) {
                $totalSchedules = Schedule::count();
            }
        } catch (\Throwable $e) {
            $totalSchedules = 0;
        }

        $totalKths = 0;
        try {
            $kthConnection = (new Kth())->getConnectionName() ?: config('database.default');
            if (Schema::connection($kthConnection)->hasTable('kths')) {
                $totalKths = Kth::count();
            }
        } catch (\Throwable $e) {
            $totalKths = 0;
        }

        $reportModel = new Report();
        $reportConnection = $reportModel->getConnectionName() ?: config('database.default');
        $hasReportsTable = false;
        try {
            $hasReportsTable = Schema::connection($reportConnection)->hasTable($reportModel->getTable());
        } catch (\Throwable $e) {
            $hasReportsTable = false;
        }

        $buildReportBaseQuery = function () use ($request) {
            $query = Report::query();
            if ($request->filled('date_from')) {
                $query->whereDate('activity_date', '>=', $request->query('date_from'));
            }
            if ($request->filled('date_to')) {
                $query->whereDate('activity_date', '<=', $request->query('date_to'));
            }
            if ($request->filled('status') && strtolower((string) $request->query('status')) !== 'semua') {
                $query->where('status', $request->query('status'));
            }
            return $query;
        };

        $totalReports = 0;
        $pendingReports = 0;
        $processedReports = 0;
        $recentReports = collect();
        $statsByPeriod = collect();

        if ($hasReportsTable) {
            try {
                $totalReports = $buildReportBaseQuery()->count();
                $pendingReports = $buildReportBaseQuery()->whereIn('status', ['draft', 'terkirim'])->count();
                $processedReports = $buildReportBaseQuery()->whereIn('status', ['diperiksa', 'disetujui', 'ditolak'])->count();
            } catch (\Throwable $e) {
                $totalReports = 0;
                $pendingReports = 0;
                $processedReports = 0;
            }

            try {
                $recentRelations = ['user:id,name,email,role,wilayah'];
                try {
                    $catConn = (new Category())->getConnectionName() ?: config('database.default');
                    if (Schema::connection($catConn)->hasTable('categories')) {
                        $recentRelations[] = 'category:id,name';
                    }
                } catch (\Throwable $e) {}

                try {
                    $photoConn = config('database.connections.db_foto') ? 'db_foto' : config('database.default');
                    if (Schema::connection($photoConn)->hasTable('report_photos')) {
                        $photoCols = ['id', 'report_id', 'photo', 'latitude', 'longitude'];
                        foreach (['address', 'imagekit_url', 'imagekit_file_id', 'storage_provider'] as $optCol) {
                            if (Schema::connection($photoConn)->hasColumn('report_photos', $optCol)) {
                                $photoCols[] = $optCol;
                            }
                        }
                        $recentRelations[] = 'photos:' . implode(',', $photoCols);
                    }
                } catch (\Throwable $e) {}

                try {
                    if (Schema::connection($reportConnection)->hasTable('report_files')) {
                        $recentRelations[] = 'files';
                    }
                } catch (\Throwable $e) {}

                $recentReports = $buildReportBaseQuery()
                    ->with($recentRelations)
                    ->latest()
                    ->limit(20)
                    ->get();
            } catch (\Throwable $e) {
                $recentReports = collect();
            }

            try {
                $statsByPeriod = $buildReportBaseQuery()
                    ->select(DB::raw('DATE(activity_date) as periode'), DB::raw('COUNT(*) as total'))
                    ->groupBy(DB::raw('DATE(activity_date)'))
                    ->orderByDesc('periode')
                    ->limit(7)
                    ->get();
            } catch (\Throwable $e) {
                $statsByPeriod = collect();
            }
        }

        $reportAggByUser = [];
        if ($hasReportsTable) {
            try {
                $aggRows = Report::query()
                    ->select('user_id', DB::raw('COUNT(*) as total_reports'), DB::raw('MAX(created_at) as last_report_at'))
                    ->groupBy('user_id')
                    ->get();
                foreach ($aggRows as $agg) {
                    $reportAggByUser[(string) $agg->user_id] = [
                        'count' => (int) $agg->total_reports,
                        'last_at' => $agg->last_report_at ? (string) $agg->last_report_at : null,
                    ];
                }
            } catch (\Throwable $e) {
                $reportAggByUser = [];
            }
        }

        $lastActiveUsers = collect();
        try {
            $lastActiveUsers = User::select('id', 'name', 'email', 'role', 'status', 'wilayah', 'updated_at')
                ->orderByDesc('updated_at')
                ->limit(10)
                ->get()
                ->map(function ($u) use ($reportAggByUser) {
                    $agg = $reportAggByUser[(string) $u->id] ?? ['count' => 0, 'last_at' => null];
                    return [
                        'id' => (string) $u->id,
                        'name' => $u->name,
                        'email' => $u->email,
                        'role' => strtolower((string) ($u->role ?? 'user')) === 'admin' ? 'admin' : 'user',
                        'status' => $u->status ?? 'Aktif',
                        'wilayah' => $u->wilayah ?? 'CDK Wilayah Garut',
                        'reports_count' => $agg['count'],
                        'last_activity_at' => $agg['last_at'] ?? $u->updated_at?->toDateTimeString(),
                    ];
                })
                ->sortByDesc(fn ($u) => (string) ($u['last_activity_at'] ?? ''))
                ->values();
        } catch (\Throwable $e) {
            $lastActiveUsers = collect();
        }

        $today = now()->startOfDay();
        $periodAFrom = $request->filled('date_from')
            ? Carbon::parse($request->query('date_from'))->startOfDay()
            : ($request->filled('date_to')
                ? Carbon::parse($request->query('date_to'))->subDays(29)->startOfDay()
                : $today->copy()->subDays(29));
        $periodATo = $request->filled('date_to')
            ? Carbon::parse($request->query('date_to'))->startOfDay()
            : $today->copy();
        $periodDays = max(1, $periodAFrom->diffInDays($periodATo) + 1);

        if (!empty($validated['compare_from']) && !empty($validated['compare_to'])) {
            $periodBFrom = Carbon::createFromFormat('Y-m-d', $validated['compare_from'])->startOfDay();
            $periodBTo = Carbon::createFromFormat('Y-m-d', $validated['compare_to'])->startOfDay();
            if (!$request->filled('date_from') && !$request->filled('date_to')) {
                $periodAFrom = $periodBTo->copy()->addDay();
                $periodATo = $periodAFrom->copy()->addDays($periodDays - 1);
            }
        } else {
            $periodBTo = $periodAFrom->copy()->subDay();
            $periodBFrom = $periodBTo->copy()->subDays($periodDays - 1);
        }

        $comparison = ['available' => false];
        if ($hasReportsTable) {
            try {
                $hasReportType = Schema::connection($reportConnection)->hasColumn('reports', 'report_type');
                $hasAchievement = Schema::connection($reportConnection)->hasColumn('reports', 'achievement_percentage');
                $hasAchievementStatus = Schema::connection($reportConnection)->hasColumn('reports', 'achievement_status');
                $hasTargetUnit = Schema::connection($reportConnection)->hasColumn('reports', 'target_unit');
                $hasTargetValue = Schema::connection($reportConnection)->hasColumn('reports', 'target_value');
                $hasActualValue = Schema::connection($reportConnection)->hasColumn('reports', 'actual_value');
                $hasMonitoringPeriod = Schema::connection($reportConnection)->hasColumn('reports', 'monitoring_period');

                $aggregatePeriod = function (Carbon $from, Carbon $to) use ($hasAchievement): array {
                    $periodQuery = Report::query()->whereDate('activity_date', '>=', $from->toDateString())
                        ->whereDate('activity_date', '<=', $to->toDateString());
                    $total = (clone $periodQuery)->count();
                    $result = [
                        'label' => $from->format('d/m/Y') . ' - ' . $to->format('d/m/Y'),
                        'date_from' => $from->toDateString(),
                        'date_to' => $to->toDateString(),
                        'total_reports' => $total,
                        'pending_reports' => (clone $periodQuery)->whereIn('status', ['draft', 'terkirim'])->count(),
                        'processed_reports' => (clone $periodQuery)->whereIn('status', ['diperiksa', 'disetujui', 'ditolak'])->count(),
                        'monitoring_reports' => 0,
                        'avg_achievement_percentage' => null,
                    ];
                    if ($hasAchievement) {
                        $average = (clone $periodQuery)
                            ->whereNotNull('achievement_percentage')
                            ->avg('achievement_percentage');
                        $result['avg_achievement_percentage'] = $average === null ? null : (float) $average;
                    }
                    return $result;
                };
                $periodA = $aggregatePeriod($periodAFrom, $periodATo);
                $periodB = $aggregatePeriod($periodBFrom, $periodBTo);

                $monitoringIndicators = function (Carbon $from, Carbon $to) use ($hasReportType, $hasAchievement, $hasAchievementStatus): array {
                    $result = [
                        'available' => $hasReportType,
                        'tercapai' => 0,
                        'belum_tercapai' => 0,
                        'tidak_tercapai' => 0,
                        'perlu_diperiksa' => 0,
                        'avg_achievement_percentage' => null,
                        'report_count' => 0,
                    ];
                    if (!$hasReportType) {
                        return $result;
                    }

                    $monitoringQuery = Report::query()
                        ->where('report_type', 'monitoring')
                        ->whereDate('activity_date', '>=', $from->toDateString())
                        ->whereDate('activity_date', '<=', $to->toDateString());
                    $result['report_count'] = (clone $monitoringQuery)->count();
                    if ($hasAchievementStatus) {
                        $statusCounts = (clone $monitoringQuery)
                            ->select('achievement_status', DB::raw('COUNT(*) as total'))
                            ->groupBy('achievement_status')
                            ->get();
                        foreach ($statusCounts as $statusCount) {
                            $status = strtolower(trim((string) $statusCount->achievement_status));
                            if ($status === 'tercapai') {
                                $result['tercapai'] = (int) $statusCount->total;
                            } elseif ($status === 'belum tercapai') {
                                $result['belum_tercapai'] = (int) $statusCount->total;
                            } elseif ($status === 'tidak tercapai') {
                                $result['tidak_tercapai'] = (int) $statusCount->total;
                            } elseif ($status === 'perlu diperiksa') {
                                $result['perlu_diperiksa'] = (int) $statusCount->total;
                            }
                        }
                    }
                    if ($hasAchievement) {
                        $average = (clone $monitoringQuery)
                            ->whereNotNull('achievement_percentage')
                            ->avg('achievement_percentage');
                        $result['avg_achievement_percentage'] = $average === null ? null : (float) $average;
                    }
                    return $result;
                };
                $periodA['monitoring_reports'] = $hasReportType
                    ? (int) (Report::query()->where('report_type', 'monitoring')
                        ->whereDate('activity_date', '>=', $periodAFrom->toDateString())
                        ->whereDate('activity_date', '<=', $periodATo->toDateString())->count())
                    : 0;
                $periodB['monitoring_reports'] = $hasReportType
                    ? (int) (Report::query()->where('report_type', 'monitoring')
                        ->whereDate('activity_date', '>=', $periodBFrom->toDateString())
                        ->whereDate('activity_date', '<=', $periodBTo->toDateString())->count())
                    : 0;

                $categoryCounts = function (Carbon $from, Carbon $to): array {
                    return Report::query()
                        ->whereDate('activity_date', '>=', $from->toDateString())
                        ->whereDate('activity_date', '<=', $to->toDateString())
                        ->select('category_id', DB::raw('COUNT(*) as total'))
                        ->groupBy('category_id')
                        ->get()
                        ->mapWithKeys(fn ($row) => [(string) ($row->category_id ?? 'null') => (int) $row->total])
                        ->all();
                };
                $categoriesA = $categoryCounts($periodAFrom, $periodATo);
                $categoriesB = $categoryCounts($periodBFrom, $periodBTo);
                $categoryIds = collect(array_merge(array_keys($categoriesA), array_keys($categoriesB)))
                    ->filter(fn ($id) => $id !== 'null')
                    ->unique()
                    ->values();
                $categoryNames = collect();
                try {
                    if ($categoryIds->isNotEmpty()) {
                        $categoryNames = Category::query()->whereIn('id', $categoryIds)->pluck('name', 'id');
                    }
                } catch (\Throwable $e) {
                    $categoryNames = collect();
                }
                $byCategory = collect(array_unique(array_merge(array_keys($categoriesA), array_keys($categoriesB))))
                    ->map(function ($id) use ($categoriesA, $categoriesB, $categoryNames) {
                        $countA = $categoriesA[$id] ?? 0;
                        $countB = $categoriesB[$id] ?? 0;
                        return [
                            'category_id' => $id === 'null' ? null : $id,
                            'category_name' => $id === 'null'
                                ? 'Tanpa kategori'
                                : (string) ($categoryNames[$id] ?? 'Kategori tidak tersedia'),
                            'period_a' => $countA,
                            'period_b' => $countB,
                            'diff' => $countA - $countB,
                        ];
                    })
                    ->sortByDesc(fn ($row) => $row['period_a'] + $row['period_b'])
                    ->values();

                $locationCounts = function (Carbon $from, Carbon $to): array {
                    return Report::query()
                        ->whereDate('activity_date', '>=', $from->toDateString())
                        ->whereDate('activity_date', '<=', $to->toDateString())
                        ->select('location', DB::raw('COUNT(*) as total'))
                        ->groupBy('location')
                        ->get()
                        ->mapWithKeys(fn ($row) => [(string) ($row->location ?: 'Tidak diketahui') => (int) $row->total])
                        ->all();
                };
                $locationsA = $locationCounts($periodAFrom, $periodATo);
                $locationsB = $locationCounts($periodBFrom, $periodBTo);
                $byLocation = collect(array_unique(array_merge(array_keys($locationsA), array_keys($locationsB))))
                    ->map(fn ($location) => [
                        'location' => $location,
                        'period_a' => $locationsA[$location] ?? 0,
                        'period_b' => $locationsB[$location] ?? 0,
                        'diff' => ($locationsA[$location] ?? 0) - ($locationsB[$location] ?? 0),
                    ])
                    ->sortByDesc(fn ($row) => $row['period_a'] + $row['period_b'])
                    ->take(10)
                    ->values();

                $byUnit = collect();
                if ($hasReportType && $hasTargetUnit && $hasTargetValue && $hasActualValue) {
                    $unitCols = ['target_unit', 'target_value', 'actual_value'];
                    if ($hasAchievement) {
                        $unitCols[] = 'achievement_percentage';
                    }
                    $unitRowsA = Report::query()
                        ->where('report_type', 'monitoring')
                        ->whereDate('activity_date', '>=', $periodAFrom->toDateString())
                        ->whereDate('activity_date', '<=', $periodATo->toDateString())
                        ->get($unitCols);
                    $unitRowsB = Report::query()
                        ->where('report_type', 'monitoring')
                        ->whereDate('activity_date', '>=', $periodBFrom->toDateString())
                        ->whereDate('activity_date', '<=', $periodBTo->toDateString())
                        ->get($unitCols);

                    $groupUnits = function ($rows): array {
                        $groups = [];
                        foreach ($rows as $row) {
                            $unit = strtolower(trim((string) ($row->target_unit ?? '')));
                            if ($unit === '') {
                                $unit = 'tanpa satuan';
                            }
                            if (!isset($groups[$unit])) {
                                $groups[$unit] = [
                                    'unit' => $unit,
                                    'report_count' => 0,
                                    'total_target' => 0.0,
                                    'total_actual' => 0.0,
                                    'achievement_sum' => 0.0,
                                    'achievement_count' => 0,
                                ];
                            }
                            $groups[$unit]['report_count']++;
                            $groups[$unit]['total_target'] += (float) ($row->target_value ?? 0);
                            $groups[$unit]['total_actual'] += (float) ($row->actual_value ?? 0);
                            if (isset($row->achievement_percentage) && $row->achievement_percentage !== null) {
                                $groups[$unit]['achievement_sum'] += (float) $row->achievement_percentage;
                                $groups[$unit]['achievement_count']++;
                            }
                        }
                        return $groups;
                    };
                    $unitsA = $groupUnits($unitRowsA);
                    $unitsB = $groupUnits($unitRowsB);
                    $byUnit = collect(array_unique(array_merge(array_keys($unitsA), array_keys($unitsB))))
                        ->map(function ($unit) use ($unitsA, $unitsB) {
                            $a = $unitsA[$unit] ?? null;
                            $b = $unitsB[$unit] ?? null;
                            return [
                                'unit' => $unit,
                                'report_count_a' => $a['report_count'] ?? 0,
                                'total_target_a' => round((float) ($a['total_target'] ?? 0), 2),
                                'total_actual_a' => round((float) ($a['total_actual'] ?? 0), 2),
                                'avg_achievement_a' => ($a['achievement_count'] ?? 0) > 0
                                    ? round($a['achievement_sum'] / $a['achievement_count'], 2)
                                    : null,
                                'report_count_b' => $b['report_count'] ?? 0,
                                'total_target_b' => round((float) ($b['total_target'] ?? 0), 2),
                                'total_actual_b' => round((float) ($b['total_actual'] ?? 0), 2),
                                'avg_achievement_b' => ($b['achievement_count'] ?? 0) > 0
                                    ? round($b['achievement_sum'] / $b['achievement_count'], 2)
                                    : null,
                            ];
                        })
                        ->sortBy('unit')
                        ->values();
                }

                $reportsDiff = $periodA['total_reports'] - $periodB['total_reports'];
                $avgA = $periodA['avg_achievement_percentage'];
                $avgB = $periodB['avg_achievement_percentage'];
                $comparison = [
                    'available' => true,
                    'period_a' => $periodA,
                    'period_b' => $periodB,
                    'deltas' => [
                        'total_reports_diff' => $reportsDiff,
                        'total_reports_pct' => $periodB['total_reports'] === 0
                            ? ($periodA['total_reports'] === 0 ? 0 : null)
                            : round(($reportsDiff / $periodB['total_reports']) * 100, 1),
                        'processed_reports_diff' => $periodA['processed_reports'] - $periodB['processed_reports'],
                        'avg_achievement_diff' => $avgA === null || $avgB === null
                            ? null
                            : round((float) $avgA - (float) $avgB, 1),
                    ],
                    'by_category' => $byCategory,
                    'by_location' => $byLocation,
                    'by_unit' => $byUnit,
                    'monitoring_by_location' => ($hasReportType && $hasAchievement)
                        ? Report::query()
                            ->where('report_type', 'monitoring')
                            ->select('location', DB::raw('COUNT(*) as report_count'), DB::raw('AVG(achievement_percentage) as avg_achievement'))
                            ->groupBy('location')
                            ->orderByDesc('report_count')
                            ->limit(20)
                            ->get()
                            ->map(fn ($row) => [
                                'location' => $row->location ?: 'Tidak diketahui',
                                'report_count' => (int) $row->report_count,
                                'avg_achievement' => $row->avg_achievement === null ? null : round((float) $row->avg_achievement, 2),
                            ])
                            ->values()
                        : collect(),
                    'monitoring_by_period' => ($hasReportType && $hasAchievement && $hasMonitoringPeriod)
                        ? Report::query()
                            ->where('report_type', 'monitoring')
                            ->select('monitoring_period', DB::raw('COUNT(*) as report_count'), DB::raw('AVG(achievement_percentage) as avg_achievement'))
                            ->groupBy('monitoring_period')
                            ->orderByDesc('report_count')
                            ->limit(20)
                            ->get()
                            ->map(fn ($row) => [
                                'monitoring_period' => $row->monitoring_period ?: 'Tidak diketahui',
                                'report_count' => (int) $row->report_count,
                                'avg_achievement' => $row->avg_achievement === null ? null : round((float) $row->avg_achievement, 2),
                            ])
                            ->values()
                        : collect(),
                    'monitoring_indicators' => [
                        'period_a' => $monitoringIndicators($periodAFrom, $periodATo),
                        'period_b' => $monitoringIndicators($periodBFrom, $periodBTo),
                    ],
                ];
            } catch (\Throwable $e) {
                $comparison = ['available' => false];
            }
        }

        return response()->json([
            'success' => true,
            'data' => [
                'summary' => [
                    'total_users' => $totalUsers,
                    'active_users' => $activeUsers,
                    'inactive_users' => $totalUsers - $activeUsers,
                    'total_reports' => $totalReports,
                    'pending_reports' => $pendingReports,
                    'processed_reports' => $processedReports,
                    'total_materials' => $totalMaterials,
                    'total_schedules' => $totalSchedules,
                    'total_kths' => $totalKths,
                ],
                'stats_by_period' => $statsByPeriod,
                'recent_reports' => $recentReports,
                'last_active_users' => $lastActiveUsers,
                'comparison' => $comparison,
            ],
        ]);
    }
}
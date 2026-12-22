<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('bug_reports', function (Blueprint $table) {
            if (!Schema::hasColumn('bug_reports', 'steps_to_reproduce')) {
                $table->text('steps_to_reproduce')->nullable()->after('description');
            }
            if (!Schema::hasColumn('bug_reports', 'feature_page')) {
                $table->string('feature_page', 150)->nullable()->after('category');
            }
            if (!Schema::hasColumn('bug_reports', 'platform')) {
                $table->string('platform', 80)->nullable()->after('app_version');
            }
            if (!Schema::hasColumn('bug_reports', 'screenshot_url')) {
                $table->text('screenshot_url')->nullable()->after('device_info');
            }
            if (!Schema::hasColumn('bug_reports', 'screenshot_path')) {
                $table->string('screenshot_path', 255)->nullable()->after('screenshot_url');
            }
            if (!Schema::hasColumn('bug_reports', 'developer_reason')) {
                $table->text('developer_reason')->nullable()->after('resolution_reason');
            }
            if (!Schema::hasColumn('bug_reports', 'in_progress_at')) {
                $table->timestamp('in_progress_at')->nullable()->after('accepted_at');
            }
            if (!Schema::hasColumn('bug_reports', 'rejected_at')) {
                $table->timestamp('rejected_at')->nullable()->after('in_progress_at');
            }
        });

        if (!Schema::hasTable('bug_report_history')) {
            Schema::create('bug_report_history', function (Blueprint $table) {
                $table->id();
                $table->foreignId('bug_report_id')
                    ->constrained('bug_reports')
                    ->cascadeOnDelete();
                $table->string('from_status', 50)->nullable();
                $table->string('to_status', 50);
                $table->string('action', 50);
                $table->text('reason')->nullable();
                $table->string('developer_id', 64)->nullable();
                $table->string('developer_name', 150)->nullable();
                $table->json('metadata')->nullable();
                $table->timestamp('created_at')->useCurrent();

                $table->index(['bug_report_id', 'created_at'], 'bug_report_history_report_created_idx');
            });
        }

        // Supabase PostgreSQL Row Level Security (RLS)
        if (DB::getDriverName() === 'pgsql') {
            DB::statement('ALTER TABLE public.bug_reports ENABLE ROW LEVEL SECURITY');
            DB::statement('ALTER TABLE public.bug_report_history ENABLE ROW LEVEL SECURITY');
            DB::statement('ALTER TABLE public.app_notifications ENABLE ROW LEVEL SECURITY');

            // User hanya dapat membaca laporan miliknya sendiri; update status hanya via backend
            DB::statement("
                DO \$\$
                BEGIN
                    IF NOT EXISTS (
                        SELECT 1 FROM pg_policies
                        WHERE schemaname = 'public' AND tablename = 'bug_reports' AND policyname = 'bug_reports_select_own'
                    ) THEN
                        CREATE POLICY bug_reports_select_own ON public.bug_reports
                        FOR SELECT USING (auth.uid()::text = user_id::text);
                    END IF;

                    IF NOT EXISTS (
                        SELECT 1 FROM pg_policies
                        WHERE schemaname = 'public' AND tablename = 'bug_report_history' AND policyname = 'bug_report_history_select_own'
                    ) THEN
                        CREATE POLICY bug_report_history_select_own ON public.bug_report_history
                        FOR SELECT USING (
                            EXISTS (
                                SELECT 1 FROM public.bug_reports br
                                WHERE br.id = bug_report_history.bug_report_id
                                AND br.user_id::text = auth.uid()::text
                            )
                        );
                    END IF;

                    IF NOT EXISTS (
                        SELECT 1 FROM pg_policies
                        WHERE schemaname = 'public' AND tablename = 'app_notifications' AND policyname = 'app_notifications_select_own'
                    ) THEN
                        CREATE POLICY app_notifications_select_own ON public.app_notifications
                        FOR SELECT USING (auth.uid()::text = user_id::text);
                    END IF;
                END
                \$\$;
            ");
        }
    }

    public function down(): void
    {
        if (DB::getDriverName() === 'pgsql') {
            DB::statement('DROP POLICY IF EXISTS bug_report_history_select_own ON public.bug_report_history');
            DB::statement('DROP POLICY IF EXISTS bug_reports_select_own ON public.bug_reports');
            DB::statement('DROP POLICY IF EXISTS app_notifications_select_own ON public.app_notifications');
        }

        Schema::dropIfExists('bug_report_history');

        Schema::table('bug_reports', function (Blueprint $table) {
            $cols = [
                'steps_to_reproduce',
                'feature_page',
                'platform',
                'screenshot_url',
                'screenshot_path',
                'developer_reason',
                'in_progress_at',
                'rejected_at',
            ];
            foreach ($cols as $col) {
                if (Schema::hasColumn('bug_reports', $col)) {
                    $table->dropColumn($col);
                }
            }
        });
    }
};

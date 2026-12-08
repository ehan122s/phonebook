<?php

namespace Tests\Feature;

use App\Models\User;
use App\Services\AiAgentService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Mockery;
use Tests\TestCase;

class AiUsageLimitTest extends TestCase
{
    use RefreshDatabase;

    public function test_usage_endpoint_requires_authentication(): void
    {
        $this->getJson('/api/ai/usage')->assertStatus(401);
    }

    public function test_user_can_view_daily_ai_usage_and_quota_decrements_after_chat(): void
    {
        config()->set('services.groq.daily_limit', 5);

        $userA = User::factory()->create();
        $userB = User::factory()->create();

        $mockAgent = Mockery::mock(AiAgentService::class);
        $mockAgent->shouldReceive('chat')
            ->once()
            ->andReturn([
                'reply' => 'Halo! Ada yang bisa dibantu?',
                'used_tools' => [],
                'model' => 'test-model',
            ]);
        $this->app->instance(AiAgentService::class, $mockAgent);

        Sanctum::actingAs($userA);

        $this->getJson('/api/ai/usage')
            ->assertOk()
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.daily_limit', 5)
            ->assertJsonPath('data.used_today', 0)
            ->assertJsonPath('data.remaining_today', 5)
            ->assertJsonPath('data.timezone', 'Asia/Jakarta');

        $this->postJson('/api/ai/chat', ['message' => 'Halo AI'])
            ->assertOk()
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.usage.daily_limit', 5)
            ->assertJsonPath('data.usage.used_today', 1)
            ->assertJsonPath('data.usage.remaining_today', 4);

        $this->getJson('/api/ai/usage')
            ->assertOk()
            ->assertJsonPath('data.used_today', 1)
            ->assertJsonPath('data.remaining_today', 4);

        // Akun lain tetap memiliki kuota harian penuh
        Sanctum::actingAs($userB);
        $this->getJson('/api/ai/usage')
            ->assertOk()
            ->assertJsonPath('data.used_today', 0)
            ->assertJsonPath('data.remaining_today', 5);
    }

    public function test_chat_returns_429_when_daily_limit_exhausted(): void
    {
        config()->set('services.groq.daily_limit', 2);

        $user = User::factory()->create();

        $mockAgent = Mockery::mock(AiAgentService::class);
        $mockAgent->shouldReceive('chat')
            ->twice()
            ->andReturn([
                'reply' => 'OK',
                'used_tools' => [],
                'model' => 'test-model',
            ]);
        $this->app->instance(AiAgentService::class, $mockAgent);

        Sanctum::actingAs($user);

        $this->postJson('/api/ai/chat', ['message' => 'Pertanyaan 1'])->assertOk();
        $this->postJson('/api/ai/chat', ['message' => 'Pertanyaan 2'])
            ->assertOk()
            ->assertJsonPath('data.usage.remaining_today', 0);

        $this->postJson('/api/ai/chat', ['message' => 'Pertanyaan 3'])
            ->assertStatus(429)
            ->assertJsonPath('success', false)
            ->assertJsonPath('data.usage.daily_limit', 2)
            ->assertJsonPath('data.usage.used_today', 2)
            ->assertJsonPath('data.usage.remaining_today', 0);
    }
}

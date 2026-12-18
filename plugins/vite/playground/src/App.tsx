import { createSignal, For, Show } from 'solid-js';
import { FeatureCard } from './components/FeatureCard.js';

export default function App() {
  const [count, setCount] = createSignal(1);
  const features = [
    {
      title: 'Zero Lock-In TSX',
      summary: 'Your .tsx files on disk remain the single source of truth.',
      badge: 'AST',
    },
    {
      title: 'Shadow-DOM Inspector',
      summary: 'Isolated SolidJS 2.0 overlay that never collides with app styles.',
      badge: 'Solid 2',
    },
    {
      title: 'AI Agent Coexistence',
      summary: 'Optimistic SHA-256 hash guards prevent concurrent overwrite races.',
      badge: 'Safe',
    },
  ];

  return (
    <main class="hero-shell flex flex-col gap-6">
      <header class="card p-6 flex flex-col gap-4" style={{ 'background-color': '#ffffff' }}>
        <h1 class="text-3xl font-bold" data-testid="hero-title">
          SolidJS Local Visual Studio
        </h1>
        <p class="text-sm" data-testid="hero-subtitle">
          Edit real TSX components in the browser alongside your IDE and AI agents.
        </p>
        <div class="flex flex-row gap-2">
          <button
            type="button"
            class="btn btn-primary"
            data-testid="counter-btn"
            onClick={() => setCount((c) => c + 1)}
          >
            Clicks: {count()}
          </button>
          <Show when={count() > 2}>
            <span class="pill" data-testid="milestone-pill">Milestone reached</span>
          </Show>
        </div>
      </header>

      <section class="flex flex-col gap-4" data-testid="features-section">
        <For each={features}>
          {(item) => (
            <FeatureCard title={item.title} summary={item.summary} badge={item.badge} />
          )}
        </For>
      </section>
    </main>
  );
}

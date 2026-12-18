import { createSignal, Show, For } from 'solid-js';

export interface BadgeProps {
  label: string;
  tone?: 'accent' | 'muted';
}

export function StatusBadge(props: BadgeProps) {
  return <span class="px-2 py-1 text-xs rounded">{props.label}</span>;
}

export function CounterPage() {
  const [count, setCount] = createSignal(0);
  const items = () => ['Alpha', 'Beta'];

  return (
    <main class="p-6 flex flex-col gap-4" style={{ 'background-color': '#14181b' }}>
      <h1 class="text-2xl font-bold text-white">Solid Visual Editor</h1>
      <p class="text-sm">Count: {count()}</p>
      <StatusBadge label="Live" tone="accent" />
      <Show when={count() > 0} fallback={<span class="text-xs">Zero state</span>}>
        <div class="p-2">Active state</div>
      </Show>
      <ul class="flex flex-col gap-2">
        <For each={items()}>
          {(item) => <li class="text-sm">{item}</li>}
        </For>
      </ul>
      <button type="button" onClick={() => setCount((c) => c + 1)}>
        Increment
      </button>
    </main>
  );
}

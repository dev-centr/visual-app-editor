import { StatusBadge } from './StatusBadge.js';

export interface FeatureCardProps {
  title: string;
  summary: string;
  badge: string;
}

export function FeatureCard(props: FeatureCardProps) {
  return (
    <article class="card flex flex-col gap-2" data-testid="feature-card">
      <div class="flex flex-row gap-2" style={{ 'align-items': 'center', 'justify-content': 'space-between' }}>
        <h3 class="text-sm font-bold" style={{ margin: '0' }}>{props.title}</h3>
        <StatusBadge label={props.badge} tone="accent" />
      </div>
      <p class="text-sm" style={{ margin: '0', color: 'var(--text-muted)' }}>
        {props.summary}
      </p>
    </article>
  );
}

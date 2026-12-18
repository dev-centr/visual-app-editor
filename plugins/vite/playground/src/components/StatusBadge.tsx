export interface StatusBadgeProps {
  label: string;
  tone?: 'neutral' | 'accent';
}

export function StatusBadge(props: StatusBadgeProps) {
  return (
    <span
      class="pill"
      data-testid="status-badge"
      style={{
        'background-color': props.tone === 'accent' ? '#dbeafe' : '#eef2f6',
        color: props.tone === 'accent' ? '#1d4ed8' : '#475569',
      }}
    >
      {props.label}
    </span>
  );
}

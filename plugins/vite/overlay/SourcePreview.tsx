import { Show } from 'solid-js';
import type { LocatedNodeInfo, PatchDiff } from '@devcentr/vae-solid-adapter';

export interface SourcePreviewProps {
  file: string;
  info: LocatedNodeInfo;
  lastDiff: PatchDiff | null;
  onOpenIde: () => void;
}

export function SourcePreview(props: SourcePreviewProps) {
  const numberedLines = () =>
    props.info.sourceExcerpt.split(/\r?\n/).map((line, i) => {
      const ln = props.info.excerptStartLine + i;
      return `${String(ln).padStart(4, ' ')} | ${line}`;
    });

  return (
    <div data-vae-ui="source-preview">
      <div class="vae-section-title">
        <span>
          {props.file}:{props.info.node.line}:{props.info.node.col}
        </span>
        <button type="button" class="vae-btn" onClick={props.onOpenIde}>
          Open in IDE
        </button>
      </div>
      <pre class="vae-code-box">{numberedLines().join('\n')}</pre>

      <Show when={props.lastDiff}>
        {(diff) => (
          <div style={{ 'margin-top': '10px' }}>
            <div class="vae-section-title">
              <span>Last Disk Patch (lines {diff().startLine}-{diff().endLine})</span>
            </div>
            <pre class="vae-code-box">{`--- before\n${diff().before}\n+++ after\n${diff().after}`}</pre>
          </div>
        )}
      </Show>
    </div>
  );
}

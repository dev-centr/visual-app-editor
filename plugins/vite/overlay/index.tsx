import { render } from '@solidjs/web';
import { VaeTransportClient, type OverlayConfig } from './client.js';
import { OverlayApp } from './OverlayApp.js';
import overlayCss from './overlay.css?inline';

export type { OverlayConfig } from './client.js';

export function mountVaeOverlay(config: OverlayConfig): () => void {
  const existing = document.querySelector('vae-visual-editor-host');
  if (existing) {
    existing.remove();
  }

  const host = document.createElement('vae-visual-editor-host');
  host.setAttribute('data-vae-ignore', 'true');
  document.documentElement.appendChild(host);

  const shadow = host.attachShadow({ mode: 'open' });
  const style = document.createElement('style');
  style.textContent = overlayCss;
  shadow.appendChild(style);

  const mountRoot = document.createElement('div');
  shadow.appendChild(mountRoot);

  const client = new VaeTransportClient(config);
  const disposeRender = render(
    () => <OverlayApp config={config} client={client} hostElement={host} />,
    mountRoot,
  );

  return () => {
    disposeRender();
    host.remove();
    (window as unknown as { __VAE_OVERLAY_MOUNTED__?: boolean }).__VAE_OVERLAY_MOUNTED__ = false;
  };
}

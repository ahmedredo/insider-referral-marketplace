/**
 * Copies text in the same click that opens a new tab. The synchronous copy runs before the tab takes
 * focus (the async clipboard API can be refused once the page loses it); the async one is the fallback.
 */
export function copyText(text: string): void {
  let done = false;
  try {
    const area = document.createElement('textarea');
    area.value = text;
    area.setAttribute('readonly', '');
    area.style.position = 'fixed';
    area.style.opacity = '0';
    document.body.appendChild(area);
    area.select();
    done = document.execCommand('copy');
    area.remove();
  } catch {
    done = false;
  }
  if (!done) navigator.clipboard?.writeText(text).catch(() => undefined);
}

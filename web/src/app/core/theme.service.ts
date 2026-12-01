import { DOCUMENT } from '@angular/common';
import { Injectable, computed, effect, inject, signal } from '@angular/core';

export type ThemeMode = 'system' | 'light' | 'dark';
const KEY = 'ir.theme';

/**
 * Light / dark / follow the system. The choice is saved; public/theme-init.js applies it before the app
 * starts so the page never flashes the wrong colors.
 */
@Injectable({ providedIn: 'root' })
export class ThemeService {
  private html = inject(DOCUMENT).documentElement;
  private media = typeof matchMedia === 'function' ? matchMedia('(prefers-color-scheme: dark)') : null;
  private systemDark = signal(this.media?.matches ?? false);

  readonly mode = signal<ThemeMode>(read());
  /** What is actually shown right now. */
  readonly dark = computed(() => this.mode() === 'dark' || (this.mode() === 'system' && this.systemDark()));

  constructor() {
    this.media?.addEventListener('change', e => this.systemDark.set(e.matches));
    effect(() => {
      const m = this.mode();
      if (m === 'system') this.html.removeAttribute('data-theme');
      else this.html.setAttribute('data-theme', m);
      try { localStorage.setItem(KEY, m); } catch { /* storage blocked */ }
    });
  }

  set(mode: ThemeMode) { this.mode.set(mode); }

  /** System → light → dark → system. */
  cycle() {
    const next: Record<ThemeMode, ThemeMode> = { system: 'light', light: 'dark', dark: 'system' };
    this.mode.set(next[this.mode()]);
  }
}

function read(): ThemeMode {
  try {
    const v = localStorage.getItem(KEY);
    return v === 'light' || v === 'dark' ? v : 'system';
  } catch {
    return 'system';
  }
}

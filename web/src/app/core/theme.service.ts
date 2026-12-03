import { DOCUMENT } from '@angular/common';
import { Injectable, computed, effect, inject, signal } from '@angular/core';

export type ThemeMode = 'light' | 'dark';
const KEY = 'ir.theme';

/**
 * Light or dark; dark unless light was picked. The choice is saved; public/theme-init.js applies it before the
 * app starts so the page never flashes the wrong colors.
 */
@Injectable({ providedIn: 'root' })
export class ThemeService {
  private html = inject(DOCUMENT).documentElement;
  readonly mode = signal<ThemeMode>(read());
  /** What is actually shown right now. */
  readonly dark = computed(() => this.mode() === 'dark');

  constructor() {
    effect(() => {
      const m = this.mode();
      this.html.setAttribute('data-theme', m);
      try { localStorage.setItem(KEY, m); } catch { /* storage blocked */ }
    });
  }

  set(mode: ThemeMode) { this.mode.set(mode); }

  /** Light ⇄ dark. */
  cycle() {
    this.mode.set(this.mode() === 'dark' ? 'light' : 'dark');
  }
}

function read(): ThemeMode {
  try {
    return localStorage.getItem(KEY) === 'light' ? 'light' : 'dark';
  } catch {
    return 'dark';
  }
}

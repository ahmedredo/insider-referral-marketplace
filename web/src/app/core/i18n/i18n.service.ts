import { DOCUMENT } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { Injectable, Pipe, PipeTransform, inject } from '@angular/core';
import { EN as EN_BASE } from './en';
import { EN_5_7 } from './en-phase5-7';

/** Every UI text, by key. The app is English only. */
const EN: Record<string, string> = { ...EN_BASE, ...EN_5_7 };

/** UI texts by key, error messages by backend error code, and date / money formatting. */
@Injectable({ providedIn: 'root' })
export class I18n {
  constructor() {
    const html = inject(DOCUMENT).documentElement;
    html.lang = 'en';
    html.dir = 'ltr';
  }

  t(key: string, params?: Record<string, unknown>): string {
    const s = EN[key] ?? key;
    return params ? s.replace(/\{(\w+)\}/g, (_, k) => String(params[k] ?? '')) : s;
  }

  has(key: string) { return key in EN; }

  /** Backend error -> readable message, keyed on the stable error code. */
  error(err: unknown): string {
    if (err instanceof HttpErrorResponse) {
      if (err.status === 0) return this.t('err.network');
      const code = err.error?.code as string | undefined;
      if (code && this.has('err.' + code)) return this.t('err.' + code);
      if (err.error?.message) return err.error.message;
    }
    return this.t('err.generic');
  }

  date(iso?: string | null, withTime = true): string {
    if (!iso) return '';
    return new Intl.DateTimeFormat('en-GB', {
      dateStyle: 'medium', ...(withTime ? { timeStyle: 'short' } : {}), timeZone: 'Africa/Cairo',
    }).format(new Date(iso));
  }

  /** A referral's fee: "Free" for 0 (a free referral), otherwise the amount in EGP. */
  price(n?: number | null): string {
    return n === 0 ? this.t('common.free') : this.money(n);
  }

  money(n?: number | null): string {
    if (n === undefined || n === null) return '';
    return new Intl.NumberFormat('en-US', { maximumFractionDigits: 2 }).format(n) + ' ' + this.t('common.egp');
  }
}

@Pipe({ name: 't', standalone: true })
export class TranslatePipe implements PipeTransform {
  private i18n = inject(I18n);
  transform(key: string, params?: Record<string, unknown>): string { return this.i18n.t(key, params); }
}

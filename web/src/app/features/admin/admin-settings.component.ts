import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Api } from '../../core/api.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';

@Component({
  selector: 'app-admin-settings',
  standalone: true,
  imports: [FormsModule, TranslatePipe],
  template: `
    <main class="container narrow stack">
      <h1>{{ 'admin.settingsTitle' | t }}</h1>
      <form class="card stack" (ngSubmit)="save()">
        @for (k of keys(); track k) {
          <label><span dir="ltr" class="mono" style="letter-spacing:0">{{ k }}</span>
            @if (values[k] === 'true' || values[k] === 'false') {
              <select [name]="k" [(ngModel)]="values[k]"><option value="true">true</option><option value="false">false</option></select>
            } @else {
              <input [name]="k" [(ngModel)]="values[k]" dir="ltr">
            }
            @if (k === 'points.daily') { <span class="muted small">{{ 'admin.settingsDailyPointsHint' | t }}</span> }
            @if (k === 'offer.maxPrice') { <span class="muted small">{{ 'admin.settingsMaxPriceHint' | t }}</span> }
            @if (k === 'payment.platformInstapay') {
              <span class="muted small">{{ 'admin.settingsInstapayHint' | t }}</span>
              @if (!(original[k] || '').trim()) { <span class="notice bad small" style="margin:0">{{ 'admin.settingsInstapayMissing' | t }}</span> }
            }
            @if (i18n.has('admin.settingsDeadlineHint.' + k)) { <span class="muted small">{{ 'admin.settingsDeadlineHint.' + k | t }}</span> }
            @if (k === 'chat.openDaysAfterCompletion') { <span class="muted small">{{ 'admin.settingsChatDaysHint' | t }}</span> }
            @if (k === 'payment.platformInstapayName') { <span class="muted small">{{ 'admin.settingsInstapayNameHint' | t }}</span> }
            @if (k === 'payment.platformInstapayLink') { <span class="muted small">{{ 'admin.settingsInstapayLinkHint' | t }}</span> }
            @if (k === 'social.instagramUrl' || k === 'social.facebookUrl') { <span class="muted small">{{ 'admin.settingsSocialHint' | t }}</span> }
          </label>
        }
        <button type="submit">{{ 'common.save' | t }}</button>
      </form>
    </main>`,
})
export class AdminSettingsComponent implements OnInit {
  private api = inject(Api);
  protected i18n = inject(I18n);
  private toast = inject(Toast);
  keys = signal<string[]>([]);
  values: Record<string, string> = {};
  original: Record<string, string> = {};

  ngOnInit() { this.api.settings().subscribe(s => this.apply(s)); }

  private apply(s: Record<string, string>) {
    this.original = { ...s };
    this.values = { ...s };
    this.keys.set(Object.keys(s));
  }

  save() {
    const changed = Object.fromEntries(Object.entries(this.values).filter(([k, v]) => v !== this.original[k]));
    if (Object.keys(changed).length === 0) return;
    this.api.updateSettings(changed).subscribe({
      next: s => { this.apply(s); this.toast.ok(this.i18n.t('admin.settingsSaved')); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}

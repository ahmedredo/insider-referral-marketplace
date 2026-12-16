import { HttpErrorResponse } from '@angular/common/http';
import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { Verification } from '../../core/api.models';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';
import { copyText } from '../../core/clipboard';

import { CompanyChoice, CompanyPickerComponent } from '../../shared/company-picker.component';

@Component({
  selector: 'app-verification',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, CompanyPickerComponent],
  styles: [`.code { font-size: 2.2rem; font-weight: 700; color: var(--brand); }
    .how { margin: 0; padding-inline-start: 1.2rem; display: flex; flex-direction: column; gap: .2rem; }
    .msg { border: 1px dashed var(--line); border-radius: var(--radius-sm); padding: .5rem .75rem; font-size: .9rem; }`],
  template: `
    <main class="container narrow stack">
      <h1>{{ 'verify.title' | t }}</h1>

      @if (current(); as v) {
        <section class="card stack">
          <div class="row spread">
            <span class="badge" [attr.data-tone]="v.status === 'APPROVED' ? 'good' : v.status === 'REJECTED' ? 'bad' : 'info'">
              {{ 'verify.status.' + v.status | t }}
            </span>
            <span class="muted small">{{ v.roleTitle }} · {{ v.companyName }}</span>
          </div>
          @if (v.status === 'PENDING') {
            @if (v.expired) {
              <div class="notice bad">{{ 'verify.expired' | t }}</div>
            } @else {
              <div class="code mono" dir="ltr">{{ v.otp }}</div>
              <ol class="small how">
                <li>{{ 'verify.howTo1' | t }}</li><li>{{ 'verify.howTo2' | t }}</li><li>{{ 'verify.howTo3' | t }}</li>
              </ol>
              <div class="msg" dir="ltr">{{ 'verify.message' | t: { code: v.otp } }}</div>
              <a class="btn" [href]="v.platformLinkedinUrl" target="_blank" rel="noopener" (click)="copyMessage(v.otp)">{{ 'verify.copyAndOpen' | t }} ↗</a>
              <p class="small muted">{{ 'verify.instructions' | t: { linkedin: v.linkedinUrl } }}</p>
              <span class="muted small">{{ 'verify.expires' | t: { t: i18n.date(v.expiresAt) } }}</span>
            }
            @if (auth.holds('CANDIDATE')) {
              <hr>
              <span class="muted small">{{ 'verify.skipNote' | t }}</span>
              <a class="btn secondary" routerLink="/opportunities">{{ 'verify.skip' | t }}</a>
            }
          }
          @if (v.status === 'REJECTED' && v.reason) { <div class="notice bad">{{ 'verify.reason' | t: { reason: v.reason } }}</div> }
        </section>
      }

      @if (!current() || current()!.status !== 'APPROVED' || showForm()) {
        <form class="card stack" (ngSubmit)="start()">
          <div class="stack" style="gap:.35rem">
            <span style="font-weight:600;font-size:.88rem">{{ 'verify.company' | t }}</span>
            <app-company-picker [(value)]="company" [initial]="current()?.companyName ?? ''" />
            <span class="muted small">{{ 'company.hint' | t }}</span>
          </div>
          @if (!auth.user()?.linkedinUrl) {
            <label>{{ 'auth.linkedin' | t }}
              <input name="li" type="url" [(ngModel)]="linkedinUrl" dir="ltr" placeholder="https://www.linkedin.com/in/your-name">
            </label>
          }
          <label>{{ 'verify.role' | t }} <input name="role" [(ngModel)]="role" required></label>
          <label class="inline">
            <input type="checkbox" [(ngModel)]="showRoleTitle" name="srt">
            <span>{{ 'verify.showRoleTitle' | t }}<span class="hint" style="display:block">{{ 'ref.showRoleTitleHint' | t }}</span></span>
          </label>
          <button type="submit" [disabled]="busy()">
            {{ (current() ? 'verify.regenerate' : 'verify.generate') | t }}
          </button>
          @if (current()?.status === 'APPROVED') { <span class="muted small">{{ 'verify.changeNote' | t }}</span> }
        </form>
      } @else {
        <button class="link" (click)="showForm.set(true)">{{ 'verify.changeNote' | t }}</button>
      }
    </main>`,
})
export class VerificationComponent implements OnInit {
  private api = inject(Api);
  auth = inject(AuthService);
  private toast = inject(Toast);
  i18n = inject(I18n);
  current = signal<Verification | null>(null);
  showForm = signal(false);

  /** Copies "My ProLink verification code is …"; the link itself then opens our LinkedIn page. */
  copyMessage(code?: string) {
    copyText(this.i18n.t('verify.message', { code: code ?? '' }));
    this.toast.ok(this.i18n.t('verify.copied'));
  }
  busy = signal(false);
  /** The picked company (existing, with id) or a new name. */
  company: CompanyChoice | null = null;
  role = '';
  /** Only asked when the account has no LinkedIn profile yet. */
  linkedinUrl = '';
  /** Job seekers see the title (otherwise only the company). Changeable later in the profile. */
  showRoleTitle = true;

  ngOnInit() {
    this.api.referrerProfile().subscribe({ next: p => (this.showRoleTitle = p.showRoleTitle !== false), error: () => {} });
    this.api.currentVerification().subscribe({
      next: v => { this.current.set(v); this.company = v.companyName ? { name: v.companyName } : null; this.role = v.roleTitle ?? ''; },
      error: (e: HttpErrorResponse) => { if (e.status !== 404) this.toast.err(this.i18n.error(e)); },
    });
  }

  start() {
    if (!this.company || !this.role.trim()) { this.toast.err(this.i18n.t(!this.company ? 'err.COMPANY_REQUIRED' : 'common.fixForm')); return; }
    const needLi = !this.auth.user()?.linkedinUrl;
    if (needLi && !this.linkedinUrl.trim()) { this.toast.err(this.i18n.t('err.LINKEDIN_REQUIRED')); return; }
    this.busy.set(true);
    this.api.startVerification({ companyId: this.company?.id, companyName: this.company?.name, roleTitle: this.role.trim(), showRoleTitle: this.showRoleTitle,
      linkedinUrl: needLi ? this.linkedinUrl.trim() : undefined }).subscribe({
      next: v => {
        this.current.set(v); this.showForm.set(false); this.busy.set(false);
        const me = this.auth.user();
        if (me && needLi) this.auth.setUser({ ...me, linkedinUrl: v.linkedinUrl, linkedinStatus: 'PENDING' });
      },
      error: e => { this.toast.err(this.i18n.error(e)); this.busy.set(false); },
    });
  }
}

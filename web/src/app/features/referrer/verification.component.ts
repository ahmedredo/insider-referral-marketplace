import { HttpErrorResponse } from '@angular/common/http';
import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { Verification } from '../../core/api.models';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';

@Component({
  selector: 'app-verification',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe],
  styles: [`.code { font-size: 2.2rem; font-weight: 700; color: var(--brand); }`],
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
              <p>{{ 'verify.instructions' | t: { linkedin: v.linkedinUrl } }}</p>
              <a class="btn" [href]="v.platformLinkedinUrl" target="_blank" rel="noopener">{{ 'verify.openPage' | t }} ↗</a>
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
          <label>{{ 'verify.company' | t }} <input name="company" [(ngModel)]="company" required list="companies"></label>
          <datalist id="companies">@for (c of companyNames(); track c) { <option [value]="c"></option> }</datalist>
          <label>{{ 'verify.role' | t }} <input name="role" [(ngModel)]="role" required></label>
          <button type="submit" [disabled]="!company.trim() || !role.trim() || busy()">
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
  companyNames = signal<string[]>([]);
  showForm = signal(false);
  busy = signal(false);
  company = '';
  role = '';

  ngOnInit() {
    this.api.currentVerification().subscribe({
      next: v => { this.current.set(v); this.company = v.companyName; this.role = v.roleTitle; },
      error: (e: HttpErrorResponse) => { if (e.status !== 404) this.toast.err(this.i18n.error(e)); },
    });
    this.api.companies().subscribe(c => this.companyNames.set(c.map(x => x.name)));
  }

  start() {
    this.busy.set(true);
    this.api.startVerification(this.company.trim(), this.role.trim()).subscribe({
      next: v => { this.current.set(v); this.showForm.set(false); this.busy.set(false); },
      error: e => { this.toast.err(this.i18n.error(e)); this.busy.set(false); },
    });
  }
}

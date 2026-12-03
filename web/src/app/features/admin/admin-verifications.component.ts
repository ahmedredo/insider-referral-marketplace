import { Component, OnInit, inject, signal } from '@angular/core';
import { Api } from '../../core/api.service';
import { AdminVerification } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';

@Component({
  selector: 'app-admin-verifications',
  standalone: true,
  imports: [TranslatePipe],
  template: `
    <main class="container stack">
      <h1>{{ 'admin.verifTitle' | t }}</h1>
      <p class="notice">{{ 'admin.verifHint' | t }}</p>
      @if (items().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
      <div class="card" style="overflow-x:auto">
        <table>
          <tbody>
            @for (v of items(); track v.id) {
              <tr>
                <td><span class="mono" style="font-size:1.2rem;font-weight:700" dir="ltr">{{ v.otp }}</span>
                  @if (v.expired) { <div><span class="badge" data-tone="bad">{{ 'admin.expired' | t }}</span></div> }</td>
                <td><strong>{{ v.fullName }}</strong><div class="muted small" dir="ltr">&#64;{{ v.username }}@if (v.email) { · {{ v.email }} }</div></td>
                <td><a [href]="v.linkedinUrl" target="_blank" rel="noopener" dir="ltr">{{ v.linkedinUrl }}</a></td>
                <td>@if (v.companyName) { {{ v.roleTitle }} } @else { <span class="badge" data-tone="info">{{ 'admin.linkedinOnly' | t }}</span> }<div class="muted small">{{ v.companyName }}
                  @if (v.newCompany) { <span class="badge" data-tone="warn" [title]="'adminCo.newInQueue' | t">{{ 'adminCo.newBadge' | t }}</span> }</div></td>
                <td class="small muted">{{ i18n.date(v.createdAt) }}</td>
                <td>
                  <div class="row">
                    <button (click)="approve(v)" [disabled]="v.expired">{{ 'admin.approve' | t }}</button>
                    <button class="danger" (click)="reject(v)">{{ 'admin.reject' | t }}</button>
                  </div>
                </td>
              </tr>
            }
          </tbody>
        </table>
      </div>
    </main>`,
})
export class AdminVerificationsComponent implements OnInit {
  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  items = signal<AdminVerification[]>([]);

  ngOnInit() { this.load(); }
  load() { this.api.verificationQueue().subscribe(l => this.items.set(l)); }

  approve(v: AdminVerification) {
    this.api.approveVerification(v.id).subscribe({
      next: () => { this.toast.ok('✓ ' + v.fullName); this.load(); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  reject(v: AdminVerification) {
    const reason = prompt(this.i18n.t('admin.rejectReason'));
    if (!reason?.trim()) return;
    this.api.rejectVerification(v.id, reason.trim()).subscribe({
      next: () => this.load(),
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}

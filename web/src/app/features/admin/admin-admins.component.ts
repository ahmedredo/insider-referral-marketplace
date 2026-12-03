import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Api } from '../../core/api.service';
import { AdminInvite } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { SkeletonComponent, Toast } from '../../shared/shared';

/**
 * Add an admin: the email becomes an admin on its next "Continue with Google". Pending invites can be removed.
 * Who added whom is kept (and every change is in the audit log).
 */
@Component({
  selector: 'app-admin-admins',
  standalone: true,
  imports: [FormsModule, TranslatePipe, SkeletonComponent],
  template: `
    <main class="container stack">
      <div class="page-head">
        <div><h1>{{ 'adminInv.title' | t }}</h1><p class="muted small">{{ 'adminInv.intro' | t }}</p></div>
      </div>

      <form class="card stack" (ngSubmit)="add()">
        <label>{{ 'adminInv.email' | t }}
          <input name="email" type="email" [(ngModel)]="email" autocomplete="off" autocapitalize="none" spellcheck="false" dir="ltr"
                 [placeholder]="'adminInv.placeholder' | t" required>
        </label>
        <p class="muted small" style="margin:0">{{ 'adminInv.hint' | t }}</p>
        <button type="submit" style="align-self:flex-start" [disabled]="busy() || !email.trim()">{{ 'adminInv.add' | t }}</button>
      </form>

      <h2>{{ 'adminInv.pending' | t }}</h2>
      @if (items(); as list) {
        @if (list.length === 0) {
          <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'adminInv.none' | t }}</span></div>
        } @else {
          <div class="card" style="overflow-x:auto"><table><tbody>
            @for (i of list; track i.id) {
              <tr>
                <td dir="ltr">{{ i.email }}</td>
                <td class="small muted">{{ 'adminInv.addedBy' | t: { who: i.invitedBy ?? '—', date: i18n.date(i.createdAt) } }}</td>
                <td><button type="button" class="secondary small" (click)="remove(i)">{{ 'adminInv.remove' | t }}</button></td>
              </tr>
            }
          </tbody></table></div>
        }
      } @else { <app-skeleton /> }
    </main>`,
})
export class AdminAdminsComponent implements OnInit {
  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  items = signal<AdminInvite[] | null>(null);
  busy = signal(false);
  email = '';

  ngOnInit() { this.load(); }

  load() { this.api.adminInvites().subscribe({ next: l => this.items.set(l), error: e => this.toast.err(this.i18n.error(e)) }); }

  add() {
    const email = this.email.trim();
    if (!email) return;
    this.busy.set(true);
    this.api.inviteAdmin(email).subscribe({
      next: i => { this.email = ''; this.busy.set(false); this.toast.ok(this.i18n.t('adminInv.added', { email: i.email })); this.load(); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  remove(i: AdminInvite) {
    if (!confirm(this.i18n.t('adminInv.removeQ', { email: i.email }))) return;
    this.api.removeAdminInvite(i.id).subscribe({
      next: () => { this.toast.ok(this.i18n.t('adminInv.removed')); this.load(); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}

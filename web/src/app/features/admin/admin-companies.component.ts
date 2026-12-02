import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Api } from '../../core/api.service';
import { AdminCompany } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { SkeletonComponent, Toast } from '../../shared/shared';
import { TaxonomyService } from '../../core/taxonomy.service';

/** Companies people added wait here: approve them, or fix the name first. */
@Component({
  selector: 'app-admin-companies',
  standalone: true,
  imports: [FormsModule, TranslatePipe, SkeletonComponent],
  styles: [`
    .tabs { display: flex; gap: .25rem; }
    .tabs button { background: transparent; color: var(--muted); border: 1px solid transparent; min-height: 34px; padding: .3rem .8rem; font-weight: 600; }
    .tabs button.on { background: var(--brand-soft); color: var(--brand-soft-ink); }
    .co { display: grid; grid-template-columns: 1fr auto; gap: .75rem; align-items: center; }
    .co .name { display: flex; align-items: center; gap: .5rem; flex-wrap: wrap; }
    .edit { display: flex; gap: .5rem; flex-wrap: wrap; }
    .edit input { min-width: 220px; flex: 1; }
    @media (max-width: 640px) { .co { grid-template-columns: 1fr; } }
  `],
  template: `
    <main class="container stack">
      <div class="page-head">
        <div><h1>{{ 'adminCo.title' | t }}</h1><p class="muted small">{{ 'adminCo.intro' | t }}</p></div>
      </div>
      <div class="row spread">
        <div class="tabs" role="tablist">
          <button role="tab" [class.on]="status() === 'PENDING'" (click)="setStatus('PENDING')">{{ 'adminCo.pending' | t }}</button>
          <button role="tab" [class.on]="status() === ''" (click)="setStatus('')">{{ 'adminCo.all' | t }}</button>
        </div>
        <form class="row" (ngSubmit)="load()" style="gap:.5rem">
          <input name="q" [(ngModel)]="q" [placeholder]="'adminCo.search' | t" [attr.aria-label]="'adminCo.search' | t">
          <button type="submit" class="secondary">{{ 'common.search' | t }}</button>
        </form>
      </div>

      @if (items(); as list) {
        @if (list.length === 0) {
          <div class="empty"><span class="icon" aria-hidden="true">🏢</span>
            <span>{{ (status() === 'PENDING' ? 'adminCo.nonePending' : 'common.empty') | t }}</span></div>
        }
        <div class="stack">
          @for (c of list; track c.id) {
            <article class="card co">
              @if (editingId() === c.id) {
                <form class="edit" (ngSubmit)="save(c)">
                  <input name="nm" [(ngModel)]="editName" maxlength="120" required [attr.aria-label]="'adminCo.name' | t">
                  <button type="submit" class="small" [disabled]="busy()">{{ 'common.save' | t }}</button>
                  <button type="button" class="small secondary" (click)="editingId.set(null)">{{ 'common.cancel' | t }}</button>
                </form>
              } @else {
                <div class="stack" style="gap:.2rem">
                  <div class="name">
                    <strong>{{ c.name }}</strong>
                    <span class="badge" [attr.data-tone]="c.status === 'APPROVED' ? 'good' : 'warn'">{{ 'adminCo.' + c.status | t }}</span>
                  </div>
                  <span class="muted small">{{ 'adminCo.usage' | t: { r: c.referrers, o: c.opportunities } }} · {{ i18n.date(c.createdAt, false) }}</span>
                  <label class="small inline" style="gap:.4rem;align-items:center">{{ 'tx.industry' | t }}
                    <select [ngModel]="c.industry?.code ?? ''" (ngModelChange)="setIndustry(c, $event)" [name]="'ind' + c.id" style="max-width:240px">
                      <option value="">{{ 'adminCo.noIndustry' | t }}</option>
                      @for (i of tx.industries(); track i.code) { <option [value]="i.code">{{ i.name }}</option> }
                    </select>
                  </label>
                </div>
              }
              @if (editingId() !== c.id) {
                <div class="row" style="gap:.5rem;justify-content:flex-end">
                  <button class="small secondary" (click)="startEdit(c)">✎ {{ 'adminCo.rename' | t }}</button>
                  @if (c.status === 'PENDING') {
                    <button class="small" (click)="approve(c)" [disabled]="busy()">✓ {{ 'review.approve' | t }}</button>
                  }
                </div>
              }
            </article>
          }
        </div>
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class AdminCompaniesComponent implements OnInit {
  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  items = signal<AdminCompany[] | null>(null);
  status = signal<'PENDING' | ''>('PENDING');
  editingId = signal<number | null>(null);
  busy = signal(false);
  editName = '';
  q = '';

  tx = inject(TaxonomyService);

  ngOnInit() { this.tx.load(); this.load(); }

  /** The company's usual industry: pre-filled when its people post a job. */
  setIndustry(c: AdminCompany, code: string) {
    this.api.adminSetCompanyIndustry(c.id, code).subscribe({
      next: x => { this.replace(x); this.toast.ok(this.i18n.t('common.saved')); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  setStatus(s: 'PENDING' | '') { this.status.set(s); this.load(); }

  load() {
    this.items.set(null);
    this.api.adminCompanies(this.status() || undefined, this.q.trim() || undefined).subscribe(l => this.items.set(l));
  }

  startEdit(c: AdminCompany) { this.editingId.set(c.id); this.editName = c.name; }

  save(c: AdminCompany) {
    if (!this.editName.trim()) return;
    this.busy.set(true);
    this.api.adminRenameCompany(c.id, this.editName.trim()).subscribe({
      next: x => { this.busy.set(false); this.editingId.set(null); this.replace(x); this.toast.ok(this.i18n.t('common.saved')); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  approve(c: AdminCompany) {
    this.busy.set(true);
    this.api.adminApproveCompany(c.id).subscribe({
      next: x => {
        this.busy.set(false);
        // in the "waiting" tab an approved company leaves the list
        if (this.status() === 'PENDING') this.items.update(l => (l ?? []).filter(y => y.id !== x.id)); else this.replace(x);
        this.toast.ok(this.i18n.t('adminCo.approved', { name: x.name }));
      },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  private replace(x: AdminCompany) { this.items.update(l => (l ?? []).map(y => (y.id === x.id ? x : y))); }
}

import { HttpClient } from '@angular/common/http';
import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Taxonomy, TaxonomyService, TxField, norm } from '../../core/taxonomy.service';
import { SkeletonComponent, Toast } from '../../shared/shared';

const A = '/api/v1/admin/taxonomy';

/**
 * Job categories: fields → specializations, and industries. Add one when many jobs land in "Other", rename, or hide
 * (hidden ones stay on existing jobs but can't be picked any more). No release needed.
 */
@Component({
  selector: 'app-admin-categories',
  standalone: true,
  imports: [FormsModule, TranslatePipe, SkeletonComponent],
  styles: [`
    .tabs { display: flex; gap: .25rem; }
    .tabs button { background: transparent; color: var(--muted); border: 1px solid transparent; min-height: 34px; padding: .3rem .8rem; font-weight: 600; }
    .tabs button.on { background: var(--brand-soft); color: var(--brand-soft-ink); }
    details.field { border: 1px solid var(--line); border-radius: var(--radius); background: var(--surface); }
    details.field > summary { cursor: pointer; padding: .75rem 1rem; display: flex; align-items: center; gap: .6rem; font-weight: 700; }
    details.field[open] > summary { border-bottom: 1px solid var(--line); }
    .items { padding: .5rem 1rem 1rem; display: grid; gap: .35rem; }
    .item { display: flex; align-items: center; gap: .5rem; flex-wrap: wrap; padding: .3rem 0; }
    .item .name { flex: 1; min-width: 160px; }
    .item.hidden .name { color: var(--muted); text-decoration: line-through; }
    .add { display: flex; gap: .5rem; margin-top: .4rem; }
    .add input { flex: 1; }
    .linkish { background: none; border: 0; color: var(--brand); padding: 0 .25rem; min-height: 0; font-weight: 600; font-size: .85rem; }
    .count { color: var(--muted); font-weight: 500; font-size: .85rem; }
  `],
  template: `
    <main class="container stack">
      <div class="page-head"><div><h1>{{ 'cat.title' | t }}</h1><p class="muted small">{{ 'cat.intro' | t }}</p></div></div>
      <div class="row spread">
        <div class="tabs" role="tablist">
          <button role="tab" [class.on]="tab() === 'professions'" (click)="tab.set('professions')">{{ 'cat.professions' | t }}</button>
          <button role="tab" [class.on]="tab() === 'industries'" (click)="tab.set('industries')">{{ 'cat.industries' | t }}</button>
        </div>
        <input [ngModel]="filter()" (ngModelChange)="filter.set($event)" name="f" [placeholder]="'cat.find' | t" [attr.aria-label]="'cat.find' | t" style="max-width:260px">
      </div>

      @if (data(); as d) {
        @if (tab() === 'professions') {
          @for (f of fields(); track f.code) {
            <details class="field" [open]="!!filter().trim()">
              <summary>
                <span [style.text-decoration]="f.active === false ? 'line-through' : null">{{ f.name }}</span>
                <span class="count">{{ 'cat.count' | t: { n: f.specializations.length } }}</span>
                @if (f.active === false) { <span class="badge" data-tone="muted">{{ 'cat.hidden' | t }}</span> }
              </summary>
              <div class="items">
                <div class="item">
                  <span class="name muted small">{{ 'cat.fieldItself' | t }}</span>
                  <button class="linkish" (click)="rename('fields', f.code, f.name)">{{ 'adminCo.rename' | t }}</button>
                  <button class="linkish" (click)="toggle('fields', f.code, f.active !== false)">{{ (f.active === false ? 'cat.show' : 'cat.hide') | t }}</button>
                </div>
                @for (s of f.specializations; track s.code) {
                  <div class="item" [class.hidden]="s.active === false">
                    <span class="name">{{ s.name }}</span>
                    <button class="linkish" (click)="rename('specializations', s.code, s.name)">{{ 'adminCo.rename' | t }}</button>
                    <button class="linkish" (click)="toggle('specializations', s.code, s.active !== false)">{{ (s.active === false ? 'cat.show' : 'cat.hide') | t }}</button>
                  </div>
                }
                <form class="add" (ngSubmit)="addSpecialization(f)">
                  <input [(ngModel)]="newSpec[f.code]" [name]="'ns-' + f.code" maxlength="120" [placeholder]="'cat.newSpecialization' | t: { field: f.name }">
                  <button type="submit" class="small" [disabled]="busy()">{{ 'cat.add' | t }}</button>
                </form>
              </div>
            </details>
          }
          <form class="card add" (ngSubmit)="addField()">
            <input [(ngModel)]="newField" name="nf" maxlength="120" [placeholder]="'cat.newField' | t">
            <button type="submit" [disabled]="busy()">{{ 'cat.addField' | t }}</button>
          </form>
        } @else {
          <section class="card items">
            @for (i of industries(); track i.code) {
              <div class="item" [class.hidden]="i.active === false">
                <span class="name">{{ i.name }}</span>
                <button class="linkish" (click)="rename('industries', i.code, i.name)">{{ 'adminCo.rename' | t }}</button>
                <button class="linkish" (click)="toggle('industries', i.code, i.active !== false)">{{ (i.active === false ? 'cat.show' : 'cat.hide') | t }}</button>
              </div>
            }
            <form class="add" (ngSubmit)="addIndustry()">
              <input [(ngModel)]="newIndustry" name="ni" maxlength="120" [placeholder]="'cat.newIndustry' | t">
              <button type="submit" class="small" [disabled]="busy()">{{ 'cat.add' | t }}</button>
            </form>
          </section>
        }
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class AdminCategoriesComponent implements OnInit {
  private http = inject(HttpClient);
  private toast = inject(Toast);
  private i18n = inject(I18n);
  private tx = inject(TaxonomyService);
  data = signal<Taxonomy | null>(null);
  tab = signal<'professions' | 'industries'>('professions');
  busy = signal(false);
  filter = signal('');
  newField = '';
  newIndustry = '';
  newSpec: Record<string, string> = {};

  fields = computed<TxField[]>(() => {
    const q = norm(this.filter().trim());
    const all = this.data()?.fields ?? [];
    if (!q) return all;
    return all.map(f => norm(f.name).includes(q) ? f : { ...f, specializations: f.specializations.filter(s => norm(s.name).includes(q)) })
      .filter(f => norm(f.name).includes(q) || f.specializations.length);
  });
  industries = computed(() => {
    const q = norm(this.filter().trim());
    return (this.data()?.industries ?? []).filter(i => !q || norm(i.name).includes(q));
  });

  ngOnInit() { this.load(); }

  load() { this.http.get<Taxonomy>(A).subscribe(d => this.data.set(d)); }

  addField() { this.post(`${A}/fields`, this.newField, () => (this.newField = '')); }
  addIndustry() { this.post(`${A}/industries`, this.newIndustry, () => (this.newIndustry = '')); }
  addSpecialization(f: TxField) { this.post(`${A}/fields/${f.code}/specializations`, this.newSpec[f.code] ?? '', () => (this.newSpec[f.code] = '')); }

  rename(kind: 'fields' | 'specializations' | 'industries', code: string, current: string) {
    const name = prompt(this.i18n.t('cat.renamePrompt'), current)?.trim();
    if (!name || name === current) return;
    this.put(`${A}/${kind}/${code}`, { name });
  }

  toggle(kind: 'fields' | 'specializations' | 'industries', code: string, active: boolean) {
    this.put(`${A}/${kind}/${code}`, { active: !active });
  }

  private post(url: string, name: string, done: () => void) {
    if (!name.trim()) return;
    this.busy.set(true);
    this.http.post(url, { name: name.trim() }).subscribe({
      next: () => { this.busy.set(false); done(); this.changed(); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  private put(url: string, body: object) {
    this.http.put<Taxonomy>(url, body).subscribe({
      next: d => { this.data.set(d); this.tx.reload(); this.toast.ok(this.i18n.t('common.saved')); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  private changed() { this.load(); this.tx.reload(); this.toast.ok(this.i18n.t('common.saved')); }
}

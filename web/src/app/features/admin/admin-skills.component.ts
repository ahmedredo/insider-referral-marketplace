import { HttpClient } from '@angular/common/http';
import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Subject, debounceTime, switchMap } from 'rxjs';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Profession } from '../../core/taxonomy.service';
import { ProfessionPickerComponent } from '../../shared/profession-picker.component';
import { SkeletonComponent, Toast } from '../../shared/shared';

type SkillType = 'SKILL' | 'TOOL' | 'CERTIFICATION';
type Status = 'ACTIVE' | 'PENDING' | 'MERGED';
interface AdminSkill { id: number; name: string; type: SkillType; status: Status; jobs: number; posters: number; aliases: string[]; createdAt?: string; }
interface Ref { id: number; name: string; }
interface Detail {
  skill: AdminSkill; broader: Ref[]; narrower: Ref[]; related: Ref[];
  specializations: { code: string; name: string; weight: number }[]; mergedInto?: string;
}
const A = '/api/v1/admin/skills';

/**
 * The shared skill list. New skills people added wait here: approve, merge into the skill they duplicate (their
 * spelling becomes another way to write it), or delete. Each skill also has its spellings, what it's part of, what
 * it's often used with, and the professions it's typical for.
 */
@Component({
  selector: 'app-admin-skills',
  standalone: true,
  imports: [FormsModule, TranslatePipe, SkeletonComponent, ProfessionPickerComponent],
  styles: [`
    .tabs { display: flex; gap: .25rem; }
    .tabs button { background: transparent; color: var(--muted); border: 1px solid transparent; min-height: 34px; padding: .3rem .8rem; font-weight: 600; }
    .tabs button.on { background: var(--brand-soft); color: var(--brand-soft-ink); }
    .layout { display: grid; grid-template-columns: minmax(280px, 1fr) minmax(320px, 1.3fr); gap: 1rem; align-items: start; }
    @media (max-width: 900px) { .layout { grid-template-columns: 1fr; } }
    .rows { display: grid; gap: .4rem; }
    .row-btn { text-align: start; display: flex; justify-content: space-between; gap: .5rem; align-items: center; width: 100%;
      background: var(--surface); color: var(--text); border: 1px solid var(--line); border-radius: var(--radius-sm); padding: .55rem .75rem; min-height: 0; }
    .row-btn.on { border-color: var(--brand); }
    .row-btn small { color: var(--muted); font-weight: 400; }
    .chips { display: flex; flex-wrap: wrap; gap: .35rem; }
    .chip { display: inline-flex; align-items: center; gap: .25rem; background: var(--surface-2); border: 1px solid var(--line);
      border-radius: 999px; padding: .1rem .25rem .1rem .6rem; font-size: .85rem; }
    .chip button { min-height: 0; height: 20px; width: 20px; padding: 0; border-radius: 50%; background: transparent; color: var(--muted); border: 0; }
    .sec { display: grid; gap: .4rem; }
    .sec h3 { margin: 0; font-size: .95rem; }
    .inline { display: flex; gap: .5rem; flex-wrap: wrap; align-items: center; }
    .inline input, .inline select { flex: 1; min-width: 140px; }
    .finder { position: relative; flex: 1; min-width: 180px; }
    .finder ul { position: absolute; inset-inline: 0; top: calc(100% + 4px); z-index: 20; background: var(--surface); border: 1px solid var(--line);
      border-radius: var(--radius-sm); box-shadow: var(--shadow-lg); list-style: none; margin: 0; padding: .3rem; }
    .finder li { padding: .4rem .55rem; border-radius: 6px; cursor: pointer; }
    .finder li:hover { background: var(--surface-2); }
  `],
  template: `
    <main class="container stack">
      <div class="page-head"><div><h1>{{ 'skillsAdmin.title' | t }}</h1><p class="muted small">{{ 'skillsAdmin.intro' | t }}</p></div></div>
      <div class="row spread">
        <div class="tabs" role="tablist">
          <button role="tab" [class.on]="status() === 'PENDING'" (click)="setStatus('PENDING')">{{ 'skillsAdmin.pending' | t }}</button>
          <button role="tab" [class.on]="status() === 'ACTIVE'" (click)="setStatus('ACTIVE')">{{ 'skillsAdmin.all' | t }}</button>
        </div>
        <div class="inline" style="flex:0 1 420px">
          <input [(ngModel)]="q" (ngModelChange)="load()" name="q" [placeholder]="'skillsAdmin.find' | t" [attr.aria-label]="'skillsAdmin.find' | t">
        </div>
      </div>

      <div class="layout">
        <section class="stack">
          @if (list(); as l) {
            @if (!l.length) { <div class="empty"><span class="icon" aria-hidden="true">🧩</span><span>{{ (status() === 'PENDING' ? 'skillsAdmin.nonePending' : 'common.empty') | t }}</span></div> }
            <div class="rows">
              @for (s of l; track s.id) {
                <button class="row-btn" [class.on]="detail()?.skill?.id === s.id" (click)="open(s.id)">
                  <span>{{ s.name }} @if (s.type !== 'SKILL') { <small>· {{ 'skills.type.' + s.type | t }}</small> }</span>
                  <small>{{ 'skillsAdmin.usage' | t: { jobs: s.jobs, people: s.posters } }}</small>
                </button>
              }
            </div>
          } @else { <app-skeleton /> }
          <form class="card inline" (ngSubmit)="create()">
            <input [(ngModel)]="newName" name="nn" maxlength="40" [placeholder]="'skillsAdmin.newSkill' | t">
            <select [(ngModel)]="newType" name="nt">
              @for (t of types; track t) { <option [value]="t">{{ 'skills.type.' + t | t }}</option> }
            </select>
            <button type="submit">{{ 'cat.add' | t }}</button>
          </form>
        </section>

        @if (detail(); as d) {
          <section class="card stack">
            <div class="row spread">
              <div>
                <h2 style="margin:0">{{ d.skill.name }}</h2>
                <span class="badge" [attr.data-tone]="d.skill.status === 'PENDING' ? 'warn' : 'good'">{{ 'skillsAdmin.status.' + d.skill.status | t }}</span>
                <span class="muted small"> {{ 'skillsAdmin.usage' | t: { jobs: d.skill.jobs, people: d.skill.posters } }}</span>
              </div>
              @if (d.skill.status === 'PENDING') { <button (click)="act('approve')">✓ {{ 'review.approve' | t }}</button> }
            </div>

            @if (d.skill.status === 'PENDING') {
              <div class="sec">
                <h3>{{ 'skillsAdmin.mergeTitle' | t }}</h3>
                <p class="muted small" style="margin:0">{{ 'skillsAdmin.mergeHint' | t }}</p>
                <div class="inline">
                  <div class="finder">
                    <input [(ngModel)]="mergeQuery" (ngModelChange)="find$.next({ q: $event, purpose: 'merge' })" name="mq" [placeholder]="'skillsAdmin.findSkill' | t">
                    @if (found().purpose === 'merge' && found().list.length) {
                      <ul>@for (s of found().list; track s.id) { <li (mousedown)="$event.preventDefault(); chooseMerge(s)">{{ s.name }}</li> }</ul>
                    }
                  </div>
                </div>
                @if (mergeTarget(); as into) {
                  <div class="notice warn inline" role="alert">
                    <span style="flex:1">{{ 'skillsAdmin.mergeConfirm' | t: { from: d.skill.name, into: into.name } }}</span>
                    <button type="button" class="small" (click)="merge(into)">{{ 'skillsAdmin.merge' | t }}</button>
                    <button type="button" class="small secondary" (click)="mergeTarget.set(null)">{{ 'common.cancel' | t }}</button>
                  </div>
                }
              </div>
            }

            <div class="sec">
              <h3>{{ 'skillsAdmin.nameType' | t }}</h3>
              <form class="inline" (ngSubmit)="save()">
                <input [(ngModel)]="editName" name="en" maxlength="40">
                <select [(ngModel)]="editType" name="et">
                  @for (t of types; track t) { <option [value]="t">{{ 'skills.type.' + t | t }}</option> }
                </select>
                <button type="submit" class="secondary small">{{ 'common.save' | t }}</button>
              </form>
            </div>

            <div class="sec">
              <h3>{{ 'skillsAdmin.aliases' | t }}</h3>
              <p class="muted small" style="margin:0">{{ 'skillsAdmin.aliasesHint' | t }}</p>
              <div class="chips">
                @for (a of d.skill.aliases; track a) {
                  <span class="chip">{{ a }}<button type="button" (click)="removeAlias(a)" [attr.aria-label]="'common.remove' | t">✕</button></span>
                } @empty { <span class="muted small">—</span> }
              </div>
              <form class="inline" (ngSubmit)="addAlias()">
                <input [(ngModel)]="newAlias" name="na" maxlength="60" [placeholder]="'skillsAdmin.newAlias' | t">
                <button type="submit" class="secondary small">{{ 'cat.add' | t }}</button>
              </form>
            </div>

            <div class="sec">
              <h3>{{ 'skillsAdmin.relations' | t }}</h3>
              <p class="muted small" style="margin:0">{{ 'skillsAdmin.relationsHint' | t }}</p>
              <div><span class="muted small">{{ 'skillsAdmin.partOf' | t }}</span>
                <div class="chips">@for (r of d.broader; track r.id) {
                  <span class="chip">{{ r.name }}<button type="button" (click)="removeRelation('BROADER', r.id)" [attr.aria-label]="'common.remove' | t">✕</button></span>
                } @empty { <span class="muted small">—</span> }</div></div>
              <div><span class="muted small">{{ 'skillsAdmin.includes' | t }}</span>
                <div class="chips">@for (r of d.narrower; track r.id) {
                  <span class="chip">{{ r.name }}<button type="button" (click)="removeRelation('BROADER', r.id)" [attr.aria-label]="'common.remove' | t">✕</button></span>
                } @empty { <span class="muted small">—</span> }</div></div>
              <div><span class="muted small">{{ 'skillsAdmin.related' | t }}</span>
                <div class="chips">@for (r of d.related; track r.id) {
                  <span class="chip">{{ r.name }}<button type="button" (click)="removeRelation('RELATED', r.id)" [attr.aria-label]="'common.remove' | t">✕</button></span>
                } @empty { <span class="muted small">—</span> }</div></div>
              <div class="inline">
                <select [(ngModel)]="relType" name="rt" style="flex:0 1 210px">
                  <option value="BROADER">{{ 'skillsAdmin.addPartOf' | t }}</option>
                  <option value="RELATED">{{ 'skillsAdmin.addRelated' | t }}</option>
                </select>
                <div class="finder">
                  <input [(ngModel)]="relQuery" (ngModelChange)="find$.next({ q: $event, purpose: 'relation' })" name="rq" [placeholder]="'skillsAdmin.findSkill' | t">
                  @if (found().purpose === 'relation' && found().list.length) {
                    <ul>@for (s of found().list; track s.id) { <li (mousedown)="$event.preventDefault(); addRelation(s)">{{ s.name }}</li> }</ul>
                  }
                </div>
              </div>
            </div>

            <div class="sec">
              <h3>{{ 'skillsAdmin.professions' | t }}</h3>
              <p class="muted small" style="margin:0">{{ 'skillsAdmin.professionsHint' | t }}</p>
              @for (l of d.specializations; track l.code) {
                <div class="inline">
                  <span style="flex:1">{{ l.name }}</span>
                  <select [ngModel]="l.weight" (ngModelChange)="link(l.code, $event)" [name]="'w' + l.code" style="flex:0 0 90px" [attr.aria-label]="'skillsAdmin.weight' | t">
                    @for (w of weights; track w) { <option [ngValue]="w">{{ w }}/10</option> }
                  </select>
                  <button type="button" class="secondary small" (click)="unlink(l.code)">{{ 'common.remove' | t }}</button>
                </div>
              }
              <div class="inline">
                <app-profession-picker [allowField]="false" [value]="linkProfession()" (valueChange)="linkProfession.set($event)" style="flex:1;min-width:220px" />
                <button type="button" class="secondary small" [disabled]="!linkProfession()?.specialization" (click)="link(linkProfession()!.specialization!, 6)">{{ 'cat.add' | t }}</button>
              </div>
            </div>

            @if (confirmDelete()) {
              <div class="notice bad inline" role="alert">
                <span style="flex:1">{{ 'skillsAdmin.deleteConfirm' | t: { name: d.skill.name } }}</span>
                <button type="button" class="danger small" (click)="remove()">{{ 'skillsAdmin.delete' | t }}</button>
                <button type="button" class="small secondary" (click)="confirmDelete.set(false)">{{ 'common.cancel' | t }}</button>
              </div>
            } @else {
              <div class="row" style="justify-content:flex-end">
                <button class="danger small" (click)="confirmDelete.set(true)">{{ 'skillsAdmin.delete' | t }}</button>
              </div>
            }
          </section>
        } @else {
          <section class="card muted">{{ 'skillsAdmin.pick' | t }}</section>
        }
      </div>
    </main>`,
})
export class AdminSkillsComponent implements OnInit {
  private http = inject(HttpClient);
  private toast = inject(Toast);
  private i18n = inject(I18n);
  types: SkillType[] = ['SKILL', 'TOOL', 'CERTIFICATION'];
  weights = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
  status = signal<Status>('PENDING');
  list = signal<AdminSkill[] | null>(null);
  detail = signal<Detail | null>(null);
  found = signal<{ purpose: 'merge' | 'relation'; list: AdminSkill[] }>({ purpose: 'merge', list: [] });
  linkProfession = signal<Profession | null>(null);
  /** Inline "are you sure" for merge and delete. */
  mergeTarget = signal<AdminSkill | null>(null);
  confirmDelete = signal(false);
  find$ = new Subject<{ q: string; purpose: 'merge' | 'relation' }>();
  q = '';
  newName = '';
  newType: SkillType = 'SKILL';
  editName = '';
  editType: SkillType = 'SKILL';
  newAlias = '';
  mergeQuery = '';
  relQuery = '';
  relType: 'BROADER' | 'RELATED' = 'BROADER';

  constructor() {
    this.find$.pipe(debounceTime(180), switchMap(f => this.http.get<AdminSkill[]>(A, { params: { status: 'ACTIVE', q: f.q } })
      .pipe(switchMap(list => [{ purpose: f.purpose, list: list.filter(s => s.id !== this.detail()?.skill.id).slice(0, 8) }]))))
      .subscribe(r => this.found.set(r));
  }

  ngOnInit() { this.load(); }

  setStatus(s: Status) { this.status.set(s); this.load(); }

  load() {
    this.http.get<AdminSkill[]>(A, { params: { status: this.status(), ...(this.q.trim() ? { q: this.q.trim() } : {}) } })
      .subscribe(l => this.list.set(l));
  }

  open(id: number) { this.http.get<Detail>(`${A}/${id}`).subscribe(d => this.show(d)); }

  private show(d: Detail) {
    this.detail.set(d);
    this.editName = d.skill.name;
    this.editType = d.skill.type;
    this.newAlias = this.mergeQuery = this.relQuery = '';
    this.found.set({ purpose: 'merge', list: [] });
    this.linkProfession.set(null);
    this.mergeTarget.set(null);
    this.confirmDelete.set(false);
  }

  create() {
    if (!this.newName.trim()) return;
    this.call(this.http.post<Detail>(A, { name: this.newName.trim(), type: this.newType }), d => { this.newName = ''; this.show(d); this.load(); });
  }

  save() { this.call(this.http.put<Detail>(`${A}/${this.id()}`, { name: this.editName.trim(), type: this.editType }), d => { this.show(d); this.load(); }); }

  act(what: 'approve') { this.call(this.http.post<Detail>(`${A}/${this.id()}/${what}`, {}), d => { this.show(d); this.load(); }); }

  /** Close the search and ask to confirm. */
  chooseMerge(into: AdminSkill) {
    this.mergeTarget.set(into);
    this.mergeQuery = into.name;
    this.found.set({ purpose: 'merge', list: [] });
  }

  merge(into: AdminSkill) {
    this.call(this.http.post<Detail>(`${A}/${this.id()}/merge`, { intoId: into.id }), d => { this.show(d); this.load(); });
  }

  remove() {
    this.http.delete(`${A}/${this.id()}`).subscribe({
      next: () => { this.detail.set(null); this.load(); this.toast.ok(this.i18n.t('common.saved')); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  addAlias() { if (this.newAlias.trim()) this.call(this.http.post<Detail>(`${A}/${this.id()}/aliases`, { alias: this.newAlias.trim() }), d => this.show(d)); }
  removeAlias(a: string) { this.call(this.http.delete<Detail>(`${A}/${this.id()}/aliases`, { params: { alias: a } }), d => this.show(d)); }

  addRelation(other: AdminSkill) {
    this.call(this.http.post<Detail>(`${A}/${this.id()}/relations`, { type: this.relType, otherId: other.id }), d => this.show(d));
  }
  removeRelation(type: 'BROADER' | 'RELATED', otherId: number) {
    this.call(this.http.delete<Detail>(`${A}/${this.id()}/relations`, { params: { type, otherId } }), d => this.show(d));
  }

  link(code: string, weight: number) { this.call(this.http.put<Detail>(`${A}/${this.id()}/specializations/${code}`, { weight }), d => this.show(d)); }
  unlink(code: string) { this.call(this.http.delete<Detail>(`${A}/${this.id()}/specializations/${code}`), d => this.show(d)); }

  private id() { return this.detail()!.skill.id; }

  private call(req: import('rxjs').Observable<Detail>, done: (d: Detail) => void) {
    req.subscribe({
      next: d => { done(d); this.toast.ok(this.i18n.t('common.saved')); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}

import { HttpClient } from '@angular/common/http';
import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { Api, OpportunityFilters } from '../../core/api.service';
import { Company, EmploymentType, Opportunity, Page, WorkMode } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Profession, TaxonomyService } from '../../core/taxonomy.service';
import { ProfessionPickerComponent } from '../../shared/profession-picker.component';
import { SkeletonComponent } from '../../shared/shared';
import { MyCategories, categoryIcon } from '../categories/categories';
import { AuthService } from '../../core/auth.service';

interface SkillRef { name: string; }
interface SkillGraph { skill: SkillRef; broader: SkillRef[]; narrower: SkillRef[]; related: SkillRef[]; }

/**
 * Jobs of every profession. Up front: what (title, profession, skill), profession picker, where. Everything else
 * sits under "More filters" so the page stays simple. Filters live in the address, so a search can be shared.
 */
@Component({
  selector: 'app-opportunity-list',
  standalone: true,
  styles: [`
    .main { display: grid; gap: .6rem; grid-template-columns: minmax(200px, 2fr) minmax(200px, 2fr) minmax(130px, 1fr) auto; align-items: center; }
    .main > * { min-width: 0; }
    .more { display: grid; gap: .6rem; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); margin-top: .6rem; }
    .bar { display: flex; flex-wrap: wrap; gap: .5rem; align-items: center; margin-top: .6rem; }
    .linkish { background: none; border: 0; color: var(--brand); padding: 0; min-height: 0; font-weight: 600; }
    .chips { display: flex; flex-wrap: wrap; gap: .3rem; }
    .skill { background: var(--surface-2); color: var(--text); border: 1px solid var(--line); border-radius: 999px; padding: .05rem .55rem;
      font-size: .78rem; min-height: 0; font-weight: 500; }
    .skill:hover { border-color: var(--brand); color: var(--brand); }
    .active-filter { display: inline-flex; align-items: center; gap: .3rem; }
    .active-filter button { min-height: 0; height: 20px; width: 20px; padding: 0; border-radius: 50%; background: transparent; border: 0; color: inherit; }
    .card-link { color: inherit; text-decoration: none; }
    .foryou { display: flex; flex-wrap: wrap; gap: .6rem; align-items: center; }
    .seg { display: inline-flex; padding: 3px; border-radius: 999px; background: var(--surface-2); border: 1px solid var(--line); }
    .seg button { min-height: 0; padding: .35rem .9rem; border-radius: 999px; background: transparent; color: var(--muted); border: 0; font-weight: 600; }
    .seg button.on { background: var(--surface); color: var(--text); box-shadow: var(--shadow, 0 1px 2px rgb(0 0 0 / .08)); }
    .invite { display: flex; flex-wrap: wrap; gap: .75rem; align-items: center; justify-content: space-between; padding: .8rem 1rem;
      border-radius: var(--radius); background: var(--brand-soft); color: var(--brand-soft-ink); }
    @media (max-width: 860px) { .main { grid-template-columns: 1fr; } }
  `],
  imports: [FormsModule, RouterLink, TranslatePipe, SkeletonComponent, ProfessionPickerComponent],
  template: `
    <main class="container stack">
      <h1>{{ 'nav.opportunities' | t }}</h1>
      <!-- job seekers' own fields: the list starts filtered to them; one tap shows every job -->
      @if (mine(); as codes) {
        @if (!profession) {
          @if (codes.length === 0) {
            <div class="invite">
              <span>✨ {{ 'myfields.invite' | t }}</span>
              <a class="btn small" routerLink="/welcome/fields" [queryParams]="{ next: '/opportunities' }">{{ 'myfields.pick' | t }}</a>
            </div>
          } @else {
            <div class="foryou">
              <div class="seg" role="tablist">
                <button type="button" role="tab" [class.on]="forYou()" [attr.aria-selected]="forYou()" (click)="setForYou(true)">{{ 'myfields.forYou' | t }}</button>
                <button type="button" role="tab" [class.on]="!forYou()" [attr.aria-selected]="!forYou()" (click)="setForYou(false)">{{ 'myfields.allJobs' | t }}</button>
              </div>
              @if (forYou()) {
                <span class="small muted">@for (c of codes; track c; let last = $last) { {{ icon(c) }} {{ tx.fieldName(c) || c }}@if (!last) { · } }</span>
                <a class="small" routerLink="/candidate/profile">{{ 'myfields.change' | t }}</a>
              }
            </div>
          }
        }
      }
      <form class="card" (ngSubmit)="apply()" role="search">
        <div class="main">
          <input name="q" [(ngModel)]="f.q" [placeholder]="'tx.searchPlaceholder' | t" [attr.aria-label]="'tx.searchPlaceholder' | t">
          <app-profession-picker [value]="profession" (valueChange)="profession = $event; apply()" />
          <input name="loc" [(ngModel)]="f.location" [placeholder]="'opp.location' | t" [attr.aria-label]="'opp.location' | t">
          <button type="submit">{{ 'common.search' | t }}</button>
        </div>
        @if (showMore()) {
          <div class="more">
            <select name="ind" [(ngModel)]="f.industry" (ngModelChange)="apply()" [attr.aria-label]="'tx.industry' | t">
              <option value="">{{ 'tx.anyIndustry' | t }}</option>
              @for (i of tx.industries(); track i.code) { <option [value]="i.code">{{ i.name }}</option> }
            </select>
            <select name="co" [(ngModel)]="f.companyId" (ngModelChange)="apply()" [attr.aria-label]="'tx.company' | t">
              <option [ngValue]="undefined">{{ 'candidate.anyCompany' | t }}</option>
              @for (c of companies(); track c.id) { <option [ngValue]="c.id">{{ c.name }}</option> }
            </select>
            <select name="sen" [(ngModel)]="f.seniority" (ngModelChange)="apply()" [attr.aria-label]="'post.seniority' | t">
              <option value="">{{ 'opp.allSeniority' | t }}</option>
              @for (s of tx.seniorities(); track s) { <option [value]="s">{{ 'seniority.' + s | t }}</option> }
            </select>
            <select name="wm" [(ngModel)]="f.workMode" (ngModelChange)="apply()" [attr.aria-label]="'post.workMode' | t">
              <option value="">{{ 'tx.anyWorkMode' | t }}</option>
              @for (w of workModes; track w) { <option [value]="w">{{ 'workMode.' + w | t }}</option> }
            </select>
            <select name="et" [(ngModel)]="f.employmentType" (ngModelChange)="apply()" [attr.aria-label]="'post.employmentType' | t">
              <option value="">{{ 'tx.anyEmployment' | t }}</option>
              @for (e of employmentTypes; track e) { <option [value]="e">{{ 'employment.' + e | t }}</option> }
            </select>
          </div>
        }
        <div class="bar small">
          <button type="button" class="linkish" (click)="showMore.set(!showMore())" [attr.aria-expanded]="showMore()">
            {{ (showMore() ? 'tx.fewerFilters' : 'tx.moreFilters') | t }}@if (!showMore() && moreCount()) { ({{ moreCount() }}) }
          </button>
          @if (f.skill) {
            <span class="badge active-filter">{{ 'tx.skillFilter' | t: { skill: f.skill } }}
              <button type="button" (click)="f.skill = ''; apply()" [attr.aria-label]="'common.clear' | t">✕</button></span>
          }
          @if (anyFilter()) { <button type="button" class="linkish" (click)="clearAll()">{{ 'tx.clearAll' | t }}</button> }
        </div>
        @if (f.skill && skillGraph(); as g) {
          <div class="bar small">
            @if (g.narrower.length) {
              <span class="muted">{{ 'skills.includes' | t: { list: names(g.narrower.slice(0, 5)) } }}@if (g.narrower.length > 5) { … }</span>
            }
            @if (g.related.length || g.broader.length) {
              <span class="muted">{{ 'skills.alsoTry' | t }}</span>
              @for (s of g.broader.concat(g.related).slice(0, 6); track s.name) {
                <button type="button" class="skill" (click)="bySkill(s.name)">{{ s.name }}</button>
              }
            }
          </div>
        }
      </form>

      @if (page(); as p) {
        <p class="muted small" style="margin:0">{{ (p.totalElements === 1 ? 'tx.resultsOne' : 'tx.results') | t: { n: p.totalElements } }}</p>
        @if (p.content.length === 0) { <div class="empty"><span class="icon" aria-hidden="true">🔍</span><span>{{ 'opp.noResults' | t }}</span></div> }
        <div class="grid">
          @for (o of p.content; track o.id) {
            <article class="card stack">
              <a class="card-link stack" [routerLink]="['/opportunities', o.id]">
                <div class="muted small">{{ o.companyName }}@if (o.industry) { · {{ o.industry.name }} }</div>
                <h3 style="margin:0">{{ o.title }}</h3>
                <div class="row small">
                  @if (o.specialization) { <span class="badge" [title]="o.field?.name ?? ''">{{ o.specialization.name }}</span> }
                  @if (o.seniority) { <span class="badge" data-tone="muted">{{ 'seniority.' + o.seniority | t }}</span> }
                  @if (o.location) { <span class="muted">{{ o.location }}</span> }
                  @if (o.workMode) { <span class="badge" data-tone="muted">{{ 'workMode.' + o.workMode | t }}</span> }
                  @if (o.internal) { <span class="badge" data-tone="info">{{ 'opp.internal' | t }}</span> }
                </div>
              </a>
              @if (o.skills.length) {
                <div class="chips">
                  @for (s of o.skills.slice(0, 4); track s) {
                    <button type="button" class="skill" (click)="bySkill(s)" [title]="'tx.skillFilter' | t: { skill: s }">{{ s }}</button>
                  }
                  @if (o.skills.length > 4) { <span class="muted small">+{{ o.skills.length - 4 }}</span> }
                </div>
              }
              <div class="muted small">{{ (o.openOffers === 1 ? 'opp.referrersOne' : 'opp.referrers') | t: { n: o.openOffers } }} · {{ i18n.date(o.createdAt, false) }}</div>
            </article>
          }
        </div>
        @if (p.totalPages > 1) {
          <div class="row">
            <button class="secondary" [disabled]="p.number === 0" (click)="search(p.number - 1)">{{ 'common.prev' | t }}</button>
            <span class="muted">{{ 'common.page' | t: { n: p.number + 1 } }} / {{ p.totalPages }}</span>
            <button class="secondary" [disabled]="p.number + 1 >= p.totalPages" (click)="search(p.number + 1)">{{ 'common.next' | t }}</button>
          </div>
        }
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class OpportunityListComponent implements OnInit {
  private api = inject(Api);
  private http = inject(HttpClient);
  private route = inject(ActivatedRoute);
  private router = inject(Router);
  tx = inject(TaxonomyService);
  i18n = inject(I18n);
  workModes: WorkMode[] = ['ONSITE', 'HYBRID', 'REMOTE'];
  employmentTypes: EmploymentType[] = ['FULL_TIME', 'PART_TIME', 'CONTRACT', 'INTERNSHIP'];
  page = signal<Page<Opportunity> | null>(null);
  companies = signal<Company[]>([]);
  showMore = signal(false);
  /** For a skill filter: what it includes (narrower skills) and what's close to it. */
  skillGraph = signal<SkillGraph | null>(null);
  profession: Profession | null = null;
  f: Required<Pick<OpportunityFilters, 'q' | 'industry' | 'seniority' | 'workMode' | 'employmentType' | 'location' | 'skill'>>
    & { companyId?: number } = this.empty();
  private tick = signal(0);   // recompute counters after changes to the plain fields above
  private auth = inject(AuthService);
  private myCats = inject(MyCategories);
  /** My fields (job seekers only); null while loading or for others. */
  mine = computed(() => (this.auth.holds('CANDIDATE') ? this.myCats.codes() : null));
  /** "For you" (my fields) unless "All jobs" was picked (?all=1). */
  forYou = signal(true);

  moreCount = computed(() => {
    this.tick();
    return [this.f.industry, this.f.companyId, this.f.seniority, this.f.workMode, this.f.employmentType].filter(x => x !== '' && x != null).length;
  });
  anyFilter = computed(() => {
    this.tick();
    return this.moreCount() > 0 || !!(this.f.q || this.f.location || this.f.skill || this.profession);
  });

  ngOnInit() {
    this.tx.load();
    // the first search waits for my fields, so the list doesn't jump from all jobs to mine
    if (this.auth.holds('CANDIDATE') && this.myCats.codes() === null) {
      const later = () => this.search(Number(this.route.snapshot.queryParamMap.get('page') ?? 0));
      this.myCats.load().subscribe({ next: later, error: () => { this.myCats.codes.set([]); later(); } });
    }
    this.api.companies().subscribe(c => this.companies.set(c));
    this.route.queryParamMap.subscribe(m => {
      const s = (k: string) => m.get(k) ?? '';
      this.f = { q: s('q'), industry: s('industry'), seniority: s('seniority'), workMode: s('workMode'),
        employmentType: s('employmentType'), location: s('location'), skill: s('skill'),
        companyId: m.get('companyId') ? Number(m.get('companyId')) : undefined };
      this.profession = m.get('specialization') || m.get('field')
        ? { field: m.get('field'), specialization: m.get('specialization') } : null;
      if (this.moreCount() > 0) this.showMore.set(true);
      this.skillGraph.set(null);
      if (this.f.skill) this.http.get<SkillGraph>('/api/v1/skills/graph', { params: { name: this.f.skill } })
        .subscribe({ next: g => this.skillGraph.set(g), error: () => this.skillGraph.set(null) });
      this.forYou.set(m.get('all') !== '1');
      this.tick.update(n => n + 1);
      if (!this.auth.holds('CANDIDATE') || this.myCats.codes() !== null) this.search(Number(m.get('page') ?? 0));
    });
  }

  /** Put the filters in the address; the search runs from there. */
  apply() {
    const p = this.profession;
    const params: Record<string, string | number | null> = {
      q: this.f.q || null, location: this.f.location || null, skill: this.f.skill || null,
      field: p?.specialization ? null : p?.field || null, specialization: p?.specialization || null,
      industry: this.f.industry || null, companyId: this.f.companyId ?? null, seniority: this.f.seniority || null,
      workMode: this.f.workMode || null, employmentType: this.f.employmentType || null, page: null,
      all: this.forYou() ? null : '1',
    };
    this.tick.update(n => n + 1);
    this.router.navigate([], { relativeTo: this.route, queryParams: params, replaceUrl: true });
  }

  bySkill(s: string) { this.f.skill = s; this.apply(); }

  setForYou(on: boolean) { this.forYou.set(on); this.apply(); }

  icon(code: string) { return categoryIcon(code); }

  /** A picked profession wins; otherwise "For you" searches all my fields at once (comma-separated). */
  private fieldParam(): string | undefined {
    const p = this.profession;
    if (p?.specialization) return undefined;
    if (p?.field) return p.field;
    const codes = this.mine();
    return this.forYou() && codes?.length ? codes.join(',') : undefined;
  }

  names(list: { name: string }[]) { return list.map(x => x.name).join(', '); }

  clearAll() { this.f = this.empty(); this.profession = null; this.apply(); }

  search(page: number) {
    const p = this.profession;
    this.page.set(null);
    this.api.searchOpportunities({
      ...this.f, field: this.fieldParam(), specialization: p?.specialization ?? undefined,
      page, size: 18,
    }).subscribe(r => this.page.set(r));
  }

  private empty() {
    return { q: '', industry: '', seniority: '', workMode: '', employmentType: '', location: '', skill: '', companyId: undefined };
  }
}

import { Component, Injectable, OnInit, computed, inject, input, output, signal } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { Observable, map, of, shareReplay, tap } from 'rxjs';
import { Api } from '../../core/api.service';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { TaxonomyService } from '../../core/taxonomy.service';
import { Toast } from '../../shared/shared';

/** Up to this many fields, like the server. */
export const MAX_CATEGORIES = 5;

/** A friendly picture for each main field; anything new gets a briefcase. Same fields as the app's icons. */
const ICONS: Record<string, string> = {
  'software-and-it': '💻', 'data-and-ai': '📊', 'engineering': '⚙️', 'architecture-and-construction': '🏗️',
  'product-and-project-management': '🗂️', 'design-and-creative': '🎨', 'marketing-and-communications': '📣',
  'sales-and-business-development': '📈', 'finance-and-accounting': '🏦', 'human-resources': '🤝',
  'operations-and-supply-chain': '🚚', 'business-strategy-and-consulting': '💡', 'customer-service-and-support': '🎧',
  'healthcare-and-medical': '🩺', 'science-and-research': '🔬', 'legal-and-compliance': '⚖️', 'education-and-training': '🎓',
  'media-content-and-languages': '🌐', 'hospitality-and-tourism': '🛎️', 'skilled-trades-and-technicians': '🛠️',
};
export const categoryIcon = (code: string) => ICONS[code] ?? '💼';

/** The signed-in job seeker's fields, loaded once and shared by the jobs list and the profile. */
@Injectable({ providedIn: 'root' })
export class MyCategories {
  private api = inject(Api);
  private auth = inject(AuthService);
  readonly codes = signal<string[] | null>(null);
  private loading$: Observable<string[]> | null = null;
  private forUser: number | null = null;

  /** Loads (once per signed-in user) and returns the codes; [] for guests and accounts without the job-seeker side. */
  load(): Observable<string[]> {
    const me = this.auth.user();
    if (!me || !this.auth.holds('CANDIDATE')) { this.codes.set([]); return of([]); }
    if (this.forUser === me.id && this.codes() !== null) return of(this.codes()!);
    if (this.forUser !== me.id || !this.loading$) {
      this.forUser = me.id;
      this.loading$ = this.api.myCategories().pipe(map(r => r.categories), tap(c => this.codes.set(c)), shareReplay(1));
    }
    return this.loading$;
  }

  save(codes: string[]) {
    return this.api.saveMyCategories(codes).pipe(map(r => r.categories), tap(c => this.codes.set(c)));
  }
}

/**
 * "What's your line of work?": every main field as a tile (picture, name, and a few of its specializations so people
 * can tell which one is theirs, only as hints). Pick up to five whole fields; specializations are never picked.
 */
@Component({
  selector: 'app-categories-picker',
  standalone: true,
  imports: [TranslatePipe],
  styles: [`
    .grid { display: grid; gap: .6rem; grid-template-columns: repeat(auto-fill, minmax(230px, 1fr)); }
    .tile { all: unset; box-sizing: border-box; cursor: pointer; display: flex; gap: .75rem; align-items: flex-start; padding: .85rem .9rem;
      border: 1.5px solid var(--line); border-radius: var(--radius); background: var(--surface); transition: border-color .12s, background .12s, transform .12s; }
    .tile:hover { border-color: color-mix(in srgb, var(--brand) 55%, var(--line)); }
    .tile:focus-visible { outline: 2px solid var(--brand); outline-offset: 2px; }
    .tile.on { border-color: var(--brand); background: var(--brand-soft); }
    .tile.off { opacity: .5; cursor: not-allowed; }
    .pic { font-size: 1.45rem; width: 2.6rem; height: 2.6rem; border-radius: 12px; display: grid; place-items: center; background: var(--surface-2); flex: none; }
    .tile.on .pic { background: var(--surface); }
    .txt { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: .15rem; }
    .name { font-weight: 700; }
    .hint { font-size: .8rem; color: var(--muted); line-height: 1.35; }
    .tick { width: 1.4rem; height: 1.4rem; border-radius: 50%; border: 1.5px solid var(--line-strong, var(--line)); display: grid; place-items: center;
      font-size: .8rem; font-weight: 800; color: transparent; flex: none; }
    .tile.on .tick { background: var(--brand); border-color: var(--brand); color: var(--brand-ink); }
    .foot { position: sticky; bottom: 0; display: flex; flex-wrap: wrap; gap: .6rem; align-items: center; justify-content: space-between;
      padding: .8rem 0; background: linear-gradient(transparent, var(--bg) 35%); }
  `],
  template: `
    <div class="grid" role="group" [attr.aria-label]="'myfields.title' | t">
      @for (f of tx.fields(); track f.code) {
        @let on = picked().includes(f.code);
        <button type="button" class="tile" [class.on]="on" [class.off]="!on && full()" [attr.aria-pressed]="on" (click)="toggle(f.code)">
          <span class="pic" aria-hidden="true">{{ icon(f.code) }}</span>
          <span class="txt">
            <span class="name">{{ f.name }}</span>
            <span class="hint">{{ hint(f.specializations) }}</span>
          </span>
          <span class="tick" aria-hidden="true">✓</span>
        </button>
      }
    </div>
    <div class="foot">
      <span class="muted small" aria-live="polite">
        {{ picked().length === 0 ? ('myfields.noneYet' | t) : full() ? ('myfields.max' | t: { n: max }) : ('myfields.count' | t: { n: picked().length, max: max }) }}
      </span>
      <div class="row">
        @if (cancelLabel()) { <button type="button" class="secondary" (click)="cancelled.emit()">{{ cancelLabel()! | t }}</button> }
        <button type="button" (click)="save()" [disabled]="busy()">{{ saveLabel() | t }}</button>
      </div>
    </div>`,
})
export class CategoriesPickerComponent implements OnInit {
  tx = inject(TaxonomyService);
  private mine = inject(MyCategories);
  private toast = inject(Toast);
  private i18n = inject(I18n);
  saveLabel = input('common.save');
  cancelLabel = input<string | null>(null);
  saved = output<string[]>();
  cancelled = output<void>();
  readonly max = MAX_CATEGORIES;
  picked = signal<string[]>([]);
  busy = signal(false);
  full = computed(() => this.picked().length >= MAX_CATEGORIES);

  ngOnInit() {
    this.tx.load();
    this.mine.load().subscribe({ next: c => this.picked.set([...c]), error: () => {} });
  }

  icon(code: string) { return categoryIcon(code); }

  /** Three of its specializations and "and more", so people can tell which field is theirs. */
  hint(specs: { name: string }[]) {
    const names = specs.slice(0, 3).map(s => s.name).join(', ');
    return specs.length > 3 ? `${names}, ${this.i18n.t('myfields.more')}` : names;
  }

  toggle(code: string) {
    const list = this.picked();
    if (list.includes(code)) this.picked.set(list.filter(c => c !== code));
    else if (!this.full()) this.picked.set([...list, code]);
    else this.toast.err(this.i18n.t('myfields.max', { n: MAX_CATEGORIES }));
  }

  save() {
    // keep the taxonomy's order, so the names read the same everywhere
    const order = this.tx.fields().map(f => f.code);
    const codes = [...this.picked()].sort((a, b) => order.indexOf(a) - order.indexOf(b));
    this.busy.set(true);
    this.mine.save(codes).subscribe({
      next: c => { this.busy.set(false); this.toast.ok(this.i18n.t(c.length ? 'myfields.saved' : 'myfields.cleared')); this.saved.emit(c); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }
}

/** Right after a job seeker signs up: pick your fields (or skip), then go on to the profile. */
@Component({
  selector: 'app-welcome-categories',
  standalone: true,
  imports: [TranslatePipe, CategoriesPickerComponent],
  template: `
    <main class="container stack" style="max-width:980px">
      <div class="row spread" style="align-items:flex-start">
        <div class="stack" style="gap:.3rem">
          <h1 style="margin:0">{{ 'myfields.title' | t }}</h1>
          <p class="muted" style="margin:0">{{ 'myfields.sub' | t: { n: max } }}</p>
        </div>
        <button type="button" class="secondary" (click)="go()">{{ 'myfields.skip' | t }}</button>
      </div>
      <app-categories-picker saveLabel="myfields.showJobs" (saved)="go()" />
    </main>`,
})
export class WelcomeCategoriesComponent {
  private router = inject(Router);
  private next = inject(ActivatedRoute).snapshot.queryParamMap.get('next');
  readonly max = MAX_CATEGORIES;

  /** Only paths on this site. */
  go() { this.router.navigateByUrl(this.next?.startsWith('/') && !this.next.startsWith('//') ? this.next : '/opportunities'); }
}

/** On the job seeker's profile: the fields I picked, and a way to change them. */
@Component({
  selector: 'app-my-categories-card',
  standalone: true,
  imports: [TranslatePipe, CategoriesPickerComponent],
  styles: [`.chip { display: inline-flex; gap: .35rem; align-items: center; padding: .25rem .65rem; border-radius: 999px;
    background: var(--brand-soft); color: var(--brand-soft-ink); font-weight: 600; font-size: .85rem; }`],
  template: `
    <section class="card stack">
      <div class="row spread">
        <div>
          <h3 style="margin:0">{{ 'myfields.card' | t }}</h3>
          <span class="muted small">{{ 'myfields.cardHint' | t }}</span>
        </div>
        @if (!editing()) {
          <button type="button" class="secondary small" (click)="editing.set(true)">{{ (codes().length ? 'myfields.change' : 'myfields.pick') | t }}</button>
        }
      </div>
      @if (editing()) {
        <app-categories-picker cancelLabel="common.cancel" (saved)="editing.set(false)" (cancelled)="editing.set(false)" />
      } @else if (codes().length) {
        <div class="row" style="gap:.4rem">
          @for (c of codes(); track c) { <span class="chip"><span aria-hidden="true">{{ icon(c) }}</span>{{ tx.fieldName(c) || c }}</span> }
        </div>
      } @else {
        <p class="muted small" style="margin:0">{{ 'myfields.cardEmpty' | t }}</p>
      }
    </section>`,
})
export class MyCategoriesCardComponent implements OnInit {
  tx = inject(TaxonomyService);
  private mine = inject(MyCategories);
  codes = computed(() => this.mine.codes() ?? []);
  editing = signal(false);

  ngOnInit() {
    this.tx.load();
    this.mine.load().subscribe({ error: () => {} });
  }
  icon(code: string) { return categoryIcon(code); }
}

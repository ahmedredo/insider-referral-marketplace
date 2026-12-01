import { Component, OnInit, computed, inject, input, model, signal } from '@angular/core';
import { NgTemplateOutlet } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Api } from '../../core/api.service';
import { Cv } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';

/** Same limit as the server. */
const MAX_CVS = 5;

/**
 * The job seeker's CV links (e.g. Google Drive share links), each with a name like "Backend Engineer".
 * mode="manage": add, edit, open and delete (profile page).
 * mode="pick": choose which one to send with a request, or add a new one on the spot.
 */
@Component({
  selector: 'app-cv-links',
  standalone: true,
  imports: [FormsModule, NgTemplateOutlet, TranslatePipe],
  styles: [`
    .list { display: flex; flex-direction: column; gap: .5rem; }
    .cv {
      display: flex; align-items: center; gap: .75rem; padding: .7rem .85rem; border: 1px solid var(--line);
      border-radius: var(--radius-sm); background: var(--surface); transition: border-color .15s ease, background-color .15s ease;
    }
    .cv.pick { cursor: pointer; }
    .cv.pick:hover { border-color: var(--line-strong); }
    .cv.chosen { border-color: var(--brand); background: var(--brand-soft); }
    .icon { width: 36px; height: 36px; border-radius: 9px; display: grid; place-items: center; background: var(--surface-2); flex: none; font-size: 1.05rem; }
    .text { flex: 1; min-width: 0; display: flex; flex-direction: column; }
    .text strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .text .host { color: var(--muted); font-size: .82rem; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .actions { display: flex; gap: .65rem; align-items: center; flex: none; font-size: .85rem; }
    .form { display: grid; gap: .6rem; padding: .85rem; border: 1px dashed var(--line-strong); border-radius: var(--radius-sm); }
    .form .row { justify-content: flex-start; }
    .hint { font-size: .8rem; color: var(--muted); font-weight: 400; }
  `],
  template: `
    @if (cvs(); as list) {
      <div class="list" [attr.role]="mode() === 'pick' ? 'radiogroup' : null" [attr.aria-label]="'cv.title' | t">
        @for (c of list; track c.id) {
          @if (editingId() === c.id) {
            <ng-container *ngTemplateOutlet="form" />
          } @else {
            <div class="cv" [class.pick]="mode() === 'pick'" [class.chosen]="mode() === 'pick' && selectedId() === c.id"
                 (click)="mode() === 'pick' && selectedId.set(c.id)"
                 [attr.role]="mode() === 'pick' ? 'radio' : null" [attr.aria-checked]="mode() === 'pick' ? selectedId() === c.id : null"
                 [attr.tabindex]="mode() === 'pick' ? 0 : null" (keydown.enter)="mode() === 'pick' && selectedId.set(c.id)"
                 (keydown.space)="$event.preventDefault(); mode() === 'pick' && selectedId.set(c.id)">
              @if (mode() === 'pick') {
                <input type="radio" name="cvPick" [checked]="selectedId() === c.id" tabindex="-1" aria-hidden="true">
              } @else {
                <span class="icon" aria-hidden="true">{{ icon(c.url) }}</span>
              }
              <div class="text">
                <strong>{{ c.label }}</strong>
                <span class="host" [title]="c.url">{{ host(c.url) }}</span>
              </div>
              <div class="actions">
                <a [href]="c.url" target="_blank" rel="noopener noreferrer" (click)="$event.stopPropagation()">{{ 'cv.open' | t }} ↗</a>
                @if (mode() === 'manage') {
                  <button class="link" (click)="startEdit(c)">{{ 'cv.edit' | t }}</button>
                  <button class="link" style="color:var(--bad)" (click)="remove(c)">
                    {{ (confirmId() === c.id ? 'cv.confirmDelete' : 'cv.delete') | t }}</button>
                }
              </div>
            </div>
          }
        }
        @if (list.length === 0 && !formOpen()) {
          <div class="empty"><span class="icon" aria-hidden="true">📄</span><span>{{ 'cv.none' | t }}</span></div>
        }
        @if (formOpen() && editingId() === null) {
          <ng-container *ngTemplateOutlet="form" />
        } @else if (!formOpen() && list.length < max) {
          <div><button class="secondary small" (click)="startAdd()">＋ {{ (list.length ? 'cv.addAnother' : 'cv.add') | t }}</button></div>
        } @else if (list.length >= max) {
          <span class="muted small">{{ 'cv.limit' | t: { n: max } }}</span>
        }
      </div>
    } @else {
      <span class="skeleton" style="height:3rem"></span>
    }

    <ng-template #form>
      <form class="form" (ngSubmit)="save()">
        <label>{{ 'cv.label' | t }}
          <input name="cvLabel" [(ngModel)]="label" maxlength="80" [placeholder]="'cv.labelPlaceholder' | t" required>
        </label>
        <label>{{ 'cv.url' | t }}
          <input name="cvUrl" type="url" [(ngModel)]="url" maxlength="1024" placeholder="https://drive.google.com/…" dir="ltr" required>
          <span class="hint">{{ 'cv.urlHint' | t }}</span>
        </label>
        @if (error()) { <div class="notice bad small">{{ error() }}</div> }
        <div class="row">
          <button type="submit" class="small" [disabled]="busy() || !label.trim() || !url.trim()">{{ 'common.save' | t }}</button>
          <button type="button" class="secondary small" (click)="cancel()">{{ 'common.cancel' | t }}</button>
        </div>
      </form>
    </ng-template>`,
})
export class CvLinksComponent implements OnInit {
  mode = input<'manage' | 'pick'>('manage');
  /** pick mode: the chosen CV id (two-way). */
  selectedId = model<number | null>(null);

  private api = inject(Api);
  private i18n = inject(I18n);
  private toast = inject(Toast);
  readonly max = MAX_CVS;

  cvs = signal<Cv[] | null>(null);
  editingId = signal<number | null>(null);
  formOpen = signal(false);
  confirmId = signal<number | null>(null);
  busy = signal(false);
  error = signal('');
  label = '';
  url = '';
  count = computed(() => this.cvs()?.length ?? 0);
  private confirmTimer: ReturnType<typeof setTimeout> | null = null;

  ngOnInit() {
    this.api.cvs().subscribe({
      next: list => {
        this.cvs.set(list);
        if (this.mode() === 'pick') {
          if (!list.some(c => c.id === this.selectedId())) this.selectedId.set(list[0]?.id ?? null);
          if (list.length === 0) this.startAdd();   // nothing saved yet: go straight to the form
        }
      },
      error: () => this.cvs.set([]),
    });
  }

  host(url: string) {
    try { return new URL(url).hostname.replace(/^www\./, ''); } catch { return url; }
  }

  icon(url: string) {
    const h = this.host(url);
    if (h.includes('drive.google') || h.includes('docs.google')) return '🟢';
    if (h.includes('dropbox')) return '🔷';
    if (h.includes('onedrive') || h.includes('sharepoint') || h.includes('1drv')) return '☁️';
    if (h.includes('github')) return '🐙';
    return '📄';
  }

  startAdd() { this.editingId.set(null); this.label = ''; this.url = ''; this.error.set(''); this.formOpen.set(true); }

  startEdit(c: Cv) { this.editingId.set(c.id); this.label = c.label; this.url = c.url; this.error.set(''); this.formOpen.set(true); }

  cancel() { this.formOpen.set(false); this.editingId.set(null); this.error.set(''); }

  save() {
    const body = { label: this.label.trim(), url: this.url.trim() };
    if (!/^https:\/\/\S+\.\S+/i.test(body.url)) { this.error.set(this.i18n.t('err.INVALID_CV_URL')); return; }
    this.busy.set(true);
    this.error.set('');
    const id = this.editingId();
    const call = id === null ? this.api.addCv(body) : this.api.updateCv(id, body);
    call.subscribe({
      next: saved => {
        this.busy.set(false);
        this.cvs.update(list => {
          const rest = (list ?? []).filter(c => c.id !== saved.id);
          return id === null ? [...rest, saved] : (list ?? []).map(c => (c.id === saved.id ? saved : c));
        });
        if (this.mode() === 'pick') this.selectedId.set(saved.id);
        this.cancel();
        this.toast.ok(this.i18n.t('cv.saved'));
      },
      error: e => { this.busy.set(false); this.error.set(this.i18n.error(e)); },
    });
  }

  /** First click asks "sure?", the second (within 4 s) deletes. */
  remove(c: Cv) {
    if (this.confirmId() !== c.id) {
      this.confirmId.set(c.id);
      if (this.confirmTimer) clearTimeout(this.confirmTimer);
      this.confirmTimer = setTimeout(() => this.confirmId.set(null), 4000);
      return;
    }
    this.confirmId.set(null);
    this.api.deleteCv(c.id).subscribe({
      next: () => { this.cvs.update(list => (list ?? []).filter(x => x.id !== c.id)); this.toast.ok(this.i18n.t('cv.deleted')); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}

import { Component, DestroyRef, OnInit, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { debounceTime, interval, merge } from 'rxjs';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { ChatSummary, MyOffer } from '../../core/api.models';
import { Realtime } from '../../core/realtime.service';
import { JobChatsComponent } from '../requests/job-chats.component';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast, SkeletonComponent } from '../../shared/shared';
import { CapacityMode, CapacityModeComponent } from '../../shared/capacity-mode.component';

@Component({
  selector: 'app-my-offers',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, SkeletonComponent, CapacityModeComponent, JobChatsComponent],
  styles: [`
    .convs { border: 1px solid var(--line); border-radius: var(--radius-sm); background: var(--surface-2); }
    .convs[open] { background: var(--surface); }
    .convs summary { list-style: none; cursor: pointer; display: flex; align-items: center; gap: .6rem; padding: .6rem .8rem; }
    .convs summary::-webkit-details-marker { display: none; }
    .convs summary .chev { margin-inline-start: auto; color: var(--muted); transition: transform .15s; }
    .convs[open] summary .chev { transform: rotate(90deg); }
    .convs.unread { border-color: color-mix(in srgb, var(--brand) 45%, transparent); }
    .convs .list { padding: 0 .55rem .4rem; }
    .count { background: var(--brand); color: var(--brand-ink); border-radius: 999px; font-size: .75rem; font-weight: 700; padding: .05rem .5rem; }
  `],
  template: `
    <main class="container stack">
      <div class="row spread">
        <h1>{{ 'offers.title' | t }}</h1>
        <a class="btn" routerLink="/referrer/post">+ {{ 'nav.post' | t }}</a>
      </div>
      @if (offers(); as list) {
        @if (list.length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
        <div class="stack">
          @for (o of list; track o.offerId) {
            <article class="card stack">
              <div class="row spread">
                <div>
                  <a [routerLink]="['/opportunities', o.opportunity.id]"><strong>{{ o.opportunity.title }}</strong></a>
                  <div class="muted small">{{ o.opportunity.companyName }} · {{ i18n.date(o.createdAt, false) }}</div>
                </div>
                <span class="badge" [attr.data-tone]="o.status === 'OPEN' ? 'good' : 'muted'">{{ 'offers.status.' + o.status | t }}</span>
              </div>
              <div class="row">
                <span>{{ i18n.money(o.price) }}</span>
                <span class="muted">{{ (o.capacityMode === 'AT_A_TIME' ? 'offers.inProgress' : 'offers.accepted') | t: { n: o.acceptedCount, cap: o.capacity } }}</span>
              </div>
              <!-- the chats with the candidates on this job live here, not on a separate page -->
              @let convs = chatsFor(o.offerId);
              @let unread = unreadFor(o.offerId);
              @if (convs.length > 0) {
                <details class="convs" [class.unread]="unread > 0" [open]="unread > 0">
                  <summary>
                    <span aria-hidden="true">💬</span>
                    <strong>{{ 'jc.title' | t }}</strong>
                    <span class="muted small">{{ (convs.length === 1 ? 'jc.countOne' : 'jc.count') | t: { n: convs.length } }}</span>
                    @if (unread > 0) { <span class="count">{{ 'inbox.unread' | t: { n: unread } }}</span> }
                    <span class="chev" aria-hidden="true">›</span>
                  </summary>
                  <div class="list"><app-job-chats [chats]="convs" /></div>
                </details>
              } @else {
                <span class="muted small">💬 {{ 'jc.none' | t }}</span>
              }
              @if (editing() === o.offerId) {
                <div class="row">
                  <label>{{ 'post.price' | t }} <input type="number" min="1" [(ngModel)]="editPrice" name="p"></label>
                  <label>{{ 'post.capacity' | t }} <input type="number" min="1" max="500" [(ngModel)]="editCapacity" name="c"></label>
                </div>
                <app-capacity-mode [(value)]="editMode" [capacity]="editCapacity" [name]="'mode' + o.offerId" />
                <div class="row">
                  <button (click)="saveEdit(o)">{{ 'common.save' | t }}</button>
                  <button class="secondary" (click)="editing.set(null)">{{ 'common.cancel' | t }}</button>
                </div>
              }
              @if (o.status === 'OPEN' || o.status === 'FULL') {
                @if (o.othersReferring > 0) {
                  <span class="muted small">{{ (o.othersReferring === 1 ? 'offers.othersOne' : 'offers.others') | t: { n: o.othersReferring } }}</span>
                }
                @if (asking()?.id === o.offerId) {
                  <!-- what happens to the post depends on whether colleagues still refer on it -->
                  <div class="notice warn stack" role="alert" style="gap:.5rem">
                    <span>{{ (asking()!.what === 'clear' ? 'offers.clearConfirm' : 'offers.deleteConfirm') | t }}</span>
                    <span class="small">{{ (o.othersReferring > 0 ? 'offers.postStays' : 'offers.postGoes') | t: { n: o.othersReferring } }}</span>
                    <div class="row">
                      <button class="danger small" (click)="asking()!.what === 'clear' ? clear(o) : remove(o)" [disabled]="busy()">
                        {{ (asking()!.what === 'clear' ? 'offers.clear' : 'offers.delete') | t }}</button>
                      <button class="secondary small" (click)="asking.set(null)">{{ 'common.cancel' | t }}</button>
                    </div>
                  </div>
                } @else {
                  <div class="row">
                    <button class="secondary" (click)="startEdit(o)">{{ 'offers.edit' | t }}</button>
                    <button class="secondary" (click)="asking.set({ id: o.offerId, what: 'clear' })">{{ 'offers.clear' | t }}</button>
                    <button class="danger" (click)="asking.set({ id: o.offerId, what: 'delete' })">{{ 'offers.delete' | t }}</button>
                  </div>
                }
              }
            </article>
          }
        </div>
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class MyOffersComponent implements OnInit {
  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  offers = signal<MyOffer[] | null>(null);
  editing = signal<number | null>(null);
  /** Inline "are you sure" for finishing or withdrawing an offer. */
  asking = signal<{ id: number; what: 'clear' | 'delete' } | null>(null);
  busy = signal(false);
  editPrice = 0;
  editCapacity = 0;
  editMode: CapacityMode = 'TOTAL';

  private realtime = inject(Realtime);
  private destroyRef = inject(DestroyRef);
  /** My conversations as a referrer, grouped onto their posts below. */
  chats = signal<ChatSummary[]>([]);

  ngOnInit() {
    this.load();
    this.loadChats();
    merge(this.realtime.chat$, this.realtime.chatRead$, this.realtime.reconnected$, interval(30_000))
      .pipe(debounceTime(300), takeUntilDestroyed(this.destroyRef))
      .subscribe(() => this.loadChats());
  }
  load() { this.api.myOffers().subscribe(l => this.offers.set(l)); }
  private loadChats() { this.api.chats('REFERRER').subscribe({ next: l => this.chats.set(l), error: () => {} }); }
  chatsFor(offerId: number) { return this.chats().filter(c => c.request.offerId === offerId); }
  unreadFor(offerId: number) { return this.chatsFor(offerId).reduce((n, c) => n + c.unread, 0); }

  startEdit(o: MyOffer) {
    this.editing.set(o.offerId);
    this.editPrice = o.price;
    this.editCapacity = o.capacity;
    this.editMode = o.capacityMode;
  }

  saveEdit(o: MyOffer) {
    this.api.updateOffer(o.offerId, { price: this.editPrice, capacity: this.editCapacity, capacityMode: this.editMode }).subscribe({
      next: () => { this.editing.set(null); this.toast.ok(this.i18n.t('common.saved')); this.load(); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  clear(o: MyOffer) {
    this.busy.set(true);
    this.api.clearOffer(o.offerId).subscribe({
      next: r => {
        this.done(r.postRemoved, r.othersReferring);
        this.toast.ok(this.i18n.t('offers.cleared', { n: r.closedRequests }));
      },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  remove(o: MyOffer) {
    this.busy.set(true);
    this.api.deleteOffer(o.offerId).subscribe({
      next: r => this.done(r.postRemoved, r.othersReferring),
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  private done(postRemoved: boolean, others: number) {
    this.busy.set(false);
    this.asking.set(null);
    this.toast.ok(this.i18n.t(postRemoved ? 'offers.removedPost' : 'offers.keptPost', { n: others }));
    this.load();
  }
}

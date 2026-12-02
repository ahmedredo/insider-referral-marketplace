import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { MyOffer } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast, SkeletonComponent } from '../../shared/shared';
import { CapacityMode, CapacityModeComponent } from '../../shared/capacity-mode.component';

@Component({
  selector: 'app-my-offers',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, SkeletonComponent, CapacityModeComponent],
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

  ngOnInit() { this.load(); }
  load() { this.api.myOffers().subscribe(l => this.offers.set(l)); }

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

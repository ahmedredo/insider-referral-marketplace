import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { MyOffer } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast, SkeletonComponent } from '../../shared/shared';

@Component({
  selector: 'app-my-offers',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, SkeletonComponent],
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
                <span class="muted">{{ 'offers.accepted' | t: { n: o.acceptedCount, cap: o.capacity } }}</span>
              </div>
              @if (editing() === o.offerId) {
                <div class="row">
                  <label>{{ 'post.price' | t }} <input type="number" min="1" [(ngModel)]="editPrice" name="p"></label>
                  <label>{{ 'post.capacity' | t }} <input type="number" min="1" max="500" [(ngModel)]="editCapacity" name="c"></label>
                  <button (click)="saveEdit(o)">{{ 'common.save' | t }}</button>
                  <button class="secondary" (click)="editing.set(null)">{{ 'common.cancel' | t }}</button>
                </div>
              }
              @if (o.status === 'OPEN' || o.status === 'FULL') {
                <div class="row">
                  <button class="secondary" (click)="startEdit(o)">{{ 'offers.edit' | t }}</button>
                  <button class="secondary" (click)="clear(o)">{{ 'offers.clear' | t }}</button>
                  <button class="danger" (click)="remove(o)">{{ 'offers.delete' | t }}</button>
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
export class MyOffersComponent implements OnInit {
  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  offers = signal<MyOffer[] | null>(null);
  editing = signal<number | null>(null);
  editPrice = 0;
  editCapacity = 0;

  ngOnInit() { this.load(); }
  load() { this.api.myOffers().subscribe(l => this.offers.set(l)); }

  startEdit(o: MyOffer) {
    this.editing.set(o.offerId);
    this.editPrice = o.price;
    this.editCapacity = o.capacity;
  }

  saveEdit(o: MyOffer) {
    this.api.updateOffer(o.offerId, { price: this.editPrice, capacity: this.editCapacity }).subscribe({
      next: () => { this.editing.set(null); this.toast.ok(this.i18n.t('common.saved')); this.load(); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  clear(o: MyOffer) {
    if (!confirm(this.i18n.t('offers.clearConfirm'))) return;
    this.api.clearOffer(o.offerId).subscribe({
      next: r => { this.toast.ok(this.i18n.t('offers.cleared', { n: r.closedRequests })); this.load(); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  remove(o: MyOffer) {
    if (!confirm(this.i18n.t('common.confirm'))) return;
    this.api.deleteOffer(o.offerId).subscribe({
      next: () => this.load(),
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}

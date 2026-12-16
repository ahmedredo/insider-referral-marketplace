import { Component, inject, input } from '@angular/core';
import { PaymentInstructions } from '../core/api.models';
import { copyText } from '../core/clipboard';
import { I18n, TranslatePipe } from '../core/i18n/i18n.service';
import { Toast } from './shared';

/** Where to send money by InstaPay: the number (copyable), the name InstaPay shows, and InstaPay's pay link. */
@Component({
  selector: 'app-instapay-box',
  standalone: true,
  imports: [TranslatePipe],
  styles: [`.payto { font-size: 1.4rem; font-weight: 700; color: var(--brand); }`],
  template: `
    @if (how(); as i) {
      <div class="notice warn stack">
        <span>{{ intro() | t }}</span>
        @if (i.payTo) {
          <div class="row" style="align-items:center;flex-wrap:wrap">
            <span class="payto mono" dir="ltr">{{ i.payTo }}</span>
            <button type="button" class="secondary small" (click)="copy(i.payTo)">{{ 'pay.copyNumber' | t }}</button>
          </div>
          @if (i.payToName) {
            <span class="small">{{ 'pay.nameOnInstapay' | t }} <strong class="mono" dir="ltr">{{ i.payToName }}</strong></span>
            <span class="small">{{ 'pay.checkName' | t }}</span>
          }
          @if (i.payLink) {
            <a class="btn" style="align-self:flex-start" [href]="i.payLink" target="_blank" rel="noopener">{{ 'pay.openInstapay' | t }} ↗</a>
            <span class="small muted">{{ 'pay.openInstapayHint' | t }}</span>
          }
        } @else {
          <span>{{ 'pay.detailsMissing' | t }}</span>
        }
      </div>
    }`,
})
export class InstapayBoxComponent {
  how = input<PaymentInstructions | undefined | null>();
  /** The sentence above the number, e.g. "Send the consultation fee by InstaPay to the platform:". */
  intro = input.required<string>();
  private i18n = inject(I18n);
  private toast = inject(Toast);

  copy(text: string) {
    copyText(text);
    this.toast.ok(this.i18n.t('pay.copied'));
  }
}

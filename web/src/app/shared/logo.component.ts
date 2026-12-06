import { Component, input } from '@angular/core';

/** The ProLink logo: two chain links on a navy tile (same drawing as branding/prolink-logo.svg). */
@Component({
  selector: 'app-logo',
  standalone: true,
  styles: [`:host { display: inline-flex; flex: none; } svg { display: block; }`],
  template: `
    <svg viewBox="0 0 110 110" [attr.width]="size()" [attr.height]="size()" aria-hidden="true" focusable="false">
      <rect width="110" height="110" rx="26" fill="#0B1220"/>
      <rect x="18" y="55" width="50" height="24" rx="12" transform="rotate(-45 43 67)" fill="none" stroke="#2CC5B2" stroke-width="9"/>
      <rect x="42" y="31" width="50" height="24" rx="12" transform="rotate(-45 67 43)" fill="none" stroke="#E8FFF9" stroke-width="9"/>
    </svg>`,
})
export class LogoComponent {
  size = input(30);
}

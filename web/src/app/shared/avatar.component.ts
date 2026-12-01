import { Component, effect, inject, input, signal } from '@angular/core';
import { Api } from '../core/api.service';

/**
 * A round picture from an uploaded file (people's photos, nickname pictures). Falls back to a letter or "?"
 * while loading, when there is no picture, or when it can't be opened.
 */
@Component({
  selector: 'app-avatar',
  standalone: true,
  styles: [`
    :host { display: inline-flex; flex: none; }
    .av {
      border-radius: 50%; overflow: hidden; display: grid; place-items: center; flex: none;
      background: var(--brand-soft); color: var(--brand-soft-ink); font-weight: 700; border: 1px solid var(--line);
    }
    .av.square { border-radius: 12px; }
    img { width: 100%; height: 100%; object-fit: cover; display: block; }
  `],
  template: `
    <span class="av" [class.square]="square()" [style.width.px]="size()" [style.height.px]="size()"
          [style.font-size.px]="size() * 0.42" [attr.title]="alt() || null">
      @if (url()) {
        <img [src]="url()" [alt]="alt()" (error)="url.set(null)" loading="lazy">
      } @else {
        <span aria-hidden="true">{{ fallback() }}</span>
      }
    </span>`,
})
export class AvatarComponent {
  fileId = input<number | null | undefined>();
  size = input(44);
  alt = input('');
  /** Shown when there's no picture: usually the first letter of the name, or "?". */
  fallback = input('?');
  square = input(false);

  private api = inject(Api);
  url = signal<string | null>(null);

  constructor() {
    effect(() => {
      const id = this.fileId();
      this.url.set(null);
      if (id) this.api.downloadUrl(id).subscribe({ next: d => this.url.set(d.url), error: () => {} });
    });
  }
}

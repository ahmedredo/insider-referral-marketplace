import { Component, input } from '@angular/core';

const paths = {
  home: 'M3 10l9-8 9 8v11h-6v-7H9v7H3Z',
  building: 'M3 21h18M5 21V3h10v18M15 9h4v12M9 7h2M9 11h2M9 15h2',
  flag: 'M5 22V4c5-5 9 4 15 0v11c-6 4-10-5-15 0',
  message: 'M4 3h16q2 0 2 2v11q0 2-2 2H9l-6 4V5q0-2 1-2ZM8 9h9M8 13h5',
  card: 'M4 4h16q2 0 2 2v12q0 2-2 2H4q-2 0-2-2V6q0-2 2-2ZM2 9h20M6 15h4',
  people: 'M15 21v-2a5 5 0 0 0-5-5H7a5 5 0 0 0-5 5v2M12 7a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0ZM16 4a3.5 3.5 0 0 1 0 7M18 14q4 1 4 7',
  briefcase: 'M2 7h20v13H2ZM8 7V4h8v3M2 12q10 4 20 0M12 13v3',
  folder: 'M2 5h7l3 3h10v12H2ZM2 11h20',
  skills: 'M12 2l3 6.5 7 1-5 5 1 7-6-3.5-6 3.5 1-7-5-5 7-1z',
  blocked: 'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0ZM5 5l14 14',
  stats: 'M3 3v18h18M8 16v-5M13 16V6M18 16V9',
  shield: 'M12 2 3.5 5.5V11c0 6 5.5 10 8.5 11 3-1 8.5-5 8.5-11V5.5L12 2ZM8 12l3 3 5-6',
  settings: 'M3 7h3m6 0h9M3 17h9m6 0h3M12 7a3 3 0 1 1-6 0 3 3 0 1 1 6 0ZM18 17a3 3 0 1 1-6 0 3 3 0 1 1 6 0Z',
  person: 'M20 21a8 7 0 0 0-16 0M16 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0Z',
  send: 'M2 10 22 2 14 22l-4-8-8-4ZM10 14 22 2',
  receipt: 'M5 2h14v20l-3-2-4 2-4-2-3 2ZM9 7h6M9 11h6M9 15h4',
};

export type AdminIcon = keyof typeof paths;

@Component({
  selector: 'app-admin-icon',
  standalone: true,
  styles: [':host { display: inline-flex; flex: none; }'],
  template: `
    <svg aria-hidden="true" width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor"
         stroke-linejoin="round" stroke-linecap="round" stroke-width="1.75">
      <path [attr.d]="paths[name()]" />
    </svg>`,
})
export class AdminIconComponent {
  name = input.required<AdminIcon>();
  readonly paths = paths;
}

import { Routes } from '@angular/router';
import { roleGuard } from './core/guards';

export const routes: Routes = [
  { path: '', title: 'ProLink — Get help from people inside the company', loadComponent: () => import('./features/common/landing.component').then(m => m.LandingComponent) },
  // links from emails: open whether signed in or not
  { path: 'forgot-password', loadComponent: () => import('./features/auth/account-email.components').then(m => m.ForgotPasswordComponent) },
  { path: 'reset-password', loadComponent: () => import('./features/auth/account-email.components').then(m => m.ResetPasswordComponent) },
  { path: 'verify-email', loadComponent: () => import('./features/auth/account-email.components').then(m => m.VerifyEmailComponent) },
  { path: 'account/password', canActivate: [roleGuard('ADMIN')], loadComponent: () => import('./features/auth/account-email.components').then(m => m.ChangePasswordComponent) },
  { path: 'notifications', canActivate: [roleGuard('ADMIN')], loadComponent: () => import('./features/common/notifications.component').then(m => m.NotificationsComponent) },

  // The website is the download page and the admin area only: job seekers and referrers use the app.
  // Admins still open a request or a job from their pages (payments, reports).
  { path: 'requests/:id', canActivate: [roleGuard('ADMIN')], loadComponent: () => import('./features/requests/request-detail.component').then(m => m.RequestDetailComponent) },
  { path: 'opportunities/:id', canActivate: [roleGuard('ADMIN')], loadComponent: () => import('./features/opportunities/opportunity-detail.component').then(m => m.OpportunityDetailComponent) },
  // public pages the stores link to (privacy policy, terms, how to delete an account: /privacy#delete-account)
  { path: 'privacy', data: { kind: 'privacy' }, title: 'Privacy Policy · ProLink', loadComponent: () => import('./features/legal/legal-page.component').then(m => m.LegalPageComponent) },
  { path: 'terms', data: { kind: 'terms' }, title: 'Terms of Use · ProLink', loadComponent: () => import('./features/legal/legal-page.component').then(m => m.LegalPageComponent) },
  // old one-word addresses of the user pages (bookmarks, older emails) go home without counting as an admin-key guess
  ...['login', 'register', 'opportunities', 'account', 'add-role', 'chats', 'messages', 'candidate', 'referrer', 'welcome', 'requests']
    .map(path => ({ path, redirectTo: '' })),

  {
    // the admin area: a sidebar (to do / manage / settings) around every admin page; its home lists what's waiting
    path: 'admin', title: 'ProLink admin', canActivate: [roleGuard('ADMIN')],
    loadComponent: () => import('./features/admin/admin-shell.component').then(m => m.AdminShellComponent), children: [
      { path: '', pathMatch: 'full', loadComponent: () => import('./features/admin/admin-shell.component').then(m => m.AdminHomeComponent) },
      { path: 'verifications', loadComponent: () => import('./features/admin/admin-verifications.component').then(m => m.AdminVerificationsComponent) },
      { path: 'settings', loadComponent: () => import('./features/admin/admin-settings.component').then(m => m.AdminSettingsComponent) },
      { path: 'stats', loadComponent: () => import('./features/admin/admin-stats.component').then(m => m.AdminStatsComponent) },
      { path: 'payments', loadComponent: () => import('./features/admin/admin-payments.component').then(m => m.AdminPaymentsComponent) },
      { path: 'reports', loadComponent: () => import('./features/admin/admin-reports.component').then(m => m.AdminReportsComponent) },
      { path: 'feedback', loadComponent: () => import('./features/admin/admin-feedback.component').then(m => m.AdminFeedbackComponent) },
      { path: 'reports/:id', loadComponent: () => import('./features/admin/admin-report-case.component').then(m => m.AdminReportCaseComponent) },
      { path: 'users', loadComponent: () => import('./features/admin/admin-users.component').then(m => m.AdminUsersComponent) },
      { path: 'companies', loadComponent: () => import('./features/admin/admin-companies.component').then(m => m.AdminCompaniesComponent) },
      { path: 'categories', loadComponent: () => import('./features/admin/admin-categories.component').then(m => m.AdminCategoriesComponent) },
      { path: 'skills', loadComponent: () => import('./features/admin/admin-skills.component').then(m => m.AdminSkillsComponent) },
      { path: 'admins', loadComponent: () => import('./features/admin/admin-admins.component').then(m => m.AdminAdminsComponent) },
      { path: 'blacklist', loadComponent: () => import('./features/admin/admin-users.component').then(m => m.AdminBlacklistComponent) },
      { path: 'users/:id', loadComponent: () => import('./features/admin/admin-users.component').then(m => m.AdminUserComponent) },
    ],
  },
  // the private admin sign-in: /<ADMIN_ENTRY_KEY>. Any other single word is an unknown page and goes home, like
  // every unknown address, so the page can't be found by trying.
  { path: ':key', loadComponent: () => import('./features/admin/admin-door.component').then(m => m.AdminDoorComponent) },
  { path: '**', redirectTo: '' },
];

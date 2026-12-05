import { inject } from '@angular/core';
import { Routes } from '@angular/router';
import { AuthService } from './core/auth.service';
import { authGuard, guestGuard, roleGuard } from './core/guards';

export const routes: Routes = [
  { path: '', loadComponent: () => import('./features/common/landing.component').then(m => m.LandingComponent) },
  { path: 'login', canActivate: [guestGuard], loadComponent: () => import('./features/auth/login.component').then(m => m.LoginComponent) },
  { path: 'register', canActivate: [guestGuard], loadComponent: () => import('./features/auth/register.component').then(m => m.RegisterComponent) },
  // links from emails: open whether signed in or not
  { path: 'forgot-password', loadComponent: () => import('./features/auth/account-email.components').then(m => m.ForgotPasswordComponent) },
  { path: 'reset-password', loadComponent: () => import('./features/auth/account-email.components').then(m => m.ResetPasswordComponent) },
  { path: 'verify-email', loadComponent: () => import('./features/auth/account-email.components').then(m => m.VerifyEmailComponent) },
  { path: 'account', canActivate: [authGuard], loadComponent: () => import('./features/auth/account-setup.component').then(m => m.AccountSetupComponent) },
  { path: 'account/password', canActivate: [roleGuard('ADMIN')], loadComponent: () => import('./features/auth/account-email.components').then(m => m.ChangePasswordComponent) },

  { path: 'opportunities', loadComponent: () => import('./features/opportunities/opportunity-list.component').then(m => m.OpportunityListComponent) },
  { path: 'opportunities/:id', loadComponent: () => import('./features/opportunities/opportunity-detail.component').then(m => m.OpportunityDetailComponent) },

  { path: 'add-role', canActivate: [authGuard], loadComponent: () => import('./features/auth/add-role.component').then(m => m.AddRoleComponent) },

  { path: 'requests/:id', canActivate: [authGuard], loadComponent: () => import('./features/requests/request-detail.component').then(m => m.RequestDetailComponent) },
  // deep links used by emails / push notifications land on the same page
  { path: 'requests/:id/chat', redirectTo: 'requests/:id' },
  { path: 'requests/:id/payment', redirectTo: 'requests/:id' },
  // right after a job seeker signs up: their line of work
  { path: 'welcome/fields', canActivate: [authGuard], loadComponent: () => import('./features/categories/categories').then(m => m.WelcomeCategoriesComponent) },
  // the Messages page is gone: chats live inside each job and request; old links land on the requests
  { path: 'chats', redirectTo: () => (inject(AuthService).holds('CANDIDATE') ? '/candidate/requests' : '/referrer/requests') },
  { path: 'notifications', canActivate: [authGuard], loadComponent: () => import('./features/common/notifications.component').then(m => m.NotificationsComponent) },

  {
    path: 'candidate', canActivate: [roleGuard('CANDIDATE')], children: [
      { path: 'profile', loadComponent: () => import('./features/candidate/candidate-profile.component').then(m => m.CandidateProfileComponent) },
      { path: 'requests', data: { side: 'CANDIDATE' }, loadComponent: () => import('./features/requests/request-list.component').then(m => m.RequestListComponent) },
    ],
  },
  {
    path: 'referrer', canActivate: [roleGuard('REFERRER')], children: [
      { path: 'profile', loadComponent: () => import('./features/referrer/referrer-profile.component').then(m => m.ReferrerProfileComponent) },
      { path: 'verification', loadComponent: () => import('./features/referrer/verification.component').then(m => m.VerificationComponent) },
      { path: 'post', loadComponent: () => import('./features/referrer/post-opportunity.component').then(m => m.PostOpportunityComponent) },
      { path: 'offers', loadComponent: () => import('./features/referrer/my-offers.component').then(m => m.MyOffersComponent) },
      { path: 'requests', data: { side: 'REFERRER' }, loadComponent: () => import('./features/requests/request-list.component').then(m => m.RequestListComponent) },
      { path: 'commissions', loadComponent: () => import('./features/referrer/commissions.component').then(m => m.CommissionsComponent) },
    ],
  },
  {
    path: 'admin', canActivate: [roleGuard('ADMIN')], children: [
      { path: 'verifications', loadComponent: () => import('./features/admin/admin-verifications.component').then(m => m.AdminVerificationsComponent) },
      { path: 'settings', loadComponent: () => import('./features/admin/admin-settings.component').then(m => m.AdminSettingsComponent) },
      { path: 'stats', loadComponent: () => import('./features/admin/admin-stats.component').then(m => m.AdminStatsComponent) },
      { path: 'payments', loadComponent: () => import('./features/admin/admin-payments.component').then(m => m.AdminPaymentsComponent) },
      { path: 'reports', loadComponent: () => import('./features/admin/admin-reports.component').then(m => m.AdminReportsComponent) },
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
  { path: '**', redirectTo: '' },
];

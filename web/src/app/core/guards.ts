import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { Role } from './api.models';
import { AuthService } from './auth.service';

export const authGuard: CanActivateFn = () => {
  const auth = inject(AuthService);
  return auth.loggedIn() ? true : inject(Router).parseUrl('/login');
};

export const guestGuard: CanActivateFn = () => {
  const auth = inject(AuthService);
  return auth.loggedIn() ? inject(Router).parseUrl(auth.homeFor()) : true;
};

/** Role check: a person can hold both roles, so any role they hold opens its pages (no switching). */
export function roleGuard(role: Role): CanActivateFn {
  return () => {
    const auth = inject(AuthService);
    const router = inject(Router);
    const me = auth.user();
    if (!me) return router.parseUrl('/login');
    return auth.holds(role, me) ? true : router.parseUrl(auth.homeFor(me));
  };
}

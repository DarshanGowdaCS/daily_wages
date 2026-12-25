import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { AuthService } from './auth.service';

export const permissionGuard: CanActivateFn = (route) => {
  const user = inject(AuthService).user();
  const required = route.data['permission'] as string | undefined;
  if (user && (user.role === 'super_admin' || !required || user.permissions.includes(required))) return true;
  return inject(Router).createUrlTree(['/access-denied']);
};

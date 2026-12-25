import { HttpInterceptorFn } from '@angular/common/http';
import { DOCUMENT } from '@angular/common';
import { inject } from '@angular/core';
import { HttpErrorResponse } from '@angular/common/http';
import { Router } from '@angular/router';
import { catchError, throwError } from 'rxjs';

export const adminInterceptor: HttpInterceptorFn = (request, next) => {
  if (!request.url.startsWith('/api/')) return next(request);
  const document = inject(DOCUMENT);
  const router = inject(Router);
  let headers = request.headers.set('X-Requested-With', 'XMLHttpRequest');
  if (!['GET', 'HEAD', 'OPTIONS'].includes(request.method)) {
    const cookieName =
      document.location.protocol === 'https:' ? '__Host-kaamnow_csrf' : 'kaamnow_csrf';
    const token = document.cookie
      .split(';')
      .map((part) => part.trim())
      .find((part) => part.startsWith(`${cookieName}=`))
      ?.slice(cookieName.length + 1);
    if (token) headers = headers.set('X-CSRF-Token', token);
  }
  return next(request.clone({ headers, withCredentials: true })).pipe(
    catchError((error: unknown) => {
      const isAuthAttempt = /\/auth\/(login|mfa\/verify|password-reset)$/.test(request.url);
      if (error instanceof HttpErrorResponse && error.status === 401 && !isAuthAttempt) {
        void router.navigate(['/login'], { queryParams: { returnUrl: router.url } });
      }
      return throwError(() => error);
    }),
  );
};

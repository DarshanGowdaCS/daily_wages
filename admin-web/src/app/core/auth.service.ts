import { Injectable, inject, signal } from '@angular/core';
import { HttpErrorResponse } from '@angular/common/http';
import { Observable, catchError, map, of, shareReplay, tap } from 'rxjs';
import { AdminApi, AdminUser } from './admin-api';

@Injectable({ providedIn: 'root' })
export class AuthService {
  private readonly api = inject(AdminApi);
  readonly user = signal<AdminUser | null>(null);
  private restored?: Observable<AdminUser | null>;

  restore(): Observable<AdminUser | null> {
    this.restored ??= this.api.session().pipe(
      map((session) => session.admin),
      tap((user) => this.user.set(user)),
      catchError((error: unknown) => {
        if (error instanceof HttpErrorResponse && error.status === 401) {
          this.user.set(null);
          return of(null);
        }
        this.user.set(null);
        return of(null);
      }),
      shareReplay({ bufferSize: 1, refCount: false }),
    );
    return this.restored;
  }

  acceptSession(user: AdminUser): void {
    this.user.set(user);
    this.restored = of(user);
  }

  clear(): void {
    this.user.set(null);
    this.restored = of(null);
  }
}

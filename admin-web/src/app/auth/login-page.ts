import { HttpErrorResponse } from '@angular/common/http';
import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, Router } from '@angular/router';
import { NgIcon, provideIcons } from '@ng-icons/core';
import { lucideArrowRight, lucideEye, lucideEyeOff, lucideShieldCheck } from '@ng-icons/lucide';
import { AdminApi, AdminSession } from '../core/admin-api';
import { AuthService } from '../core/auth.service';

@Component({
  selector: 'app-login-page',
  imports: [FormsModule, NgIcon],
  providers: [provideIcons({ lucideArrowRight, lucideEye, lucideEyeOff, lucideShieldCheck })],
  templateUrl: './login-page.html',
  styleUrl: './login-page.css',
})
export class LoginPage {
  private readonly api = inject(AdminApi);
  private readonly auth = inject(AuthService);
  private readonly router = inject(Router);
  private readonly route = inject(ActivatedRoute);

  email = '';
  password = '';
  mfaCode = '';
  challengeId = '';
  readonly showPassword = signal(false);
  readonly resetMode = signal(false);
  readonly busy = signal(false);
  readonly message = signal('');
  readonly error = signal('');

  submit(): void {
    if (this.busy()) return;
    this.busy.set(true);
    this.error.set('');
    this.message.set('');
    if (this.resetMode()) {
      this.api.requestPasswordReset(this.email.trim()).subscribe({
        next: () => {
          this.busy.set(false);
          this.message.set('If an administrator account exists for that email, reset instructions will be sent.');
        },
        error: () => this.fail('Password reset is temporarily unavailable. Try again later.'),
      });
      return;
    }
    if (this.challengeId) {
      this.api.verifyMfa(this.challengeId, this.mfaCode).subscribe({
        next: (session) => this.signedIn(session),
        error: () => this.fail('The verification code could not be confirmed. Check it and try again.'),
      });
      return;
    }
    this.api.login(this.email.trim(), this.password).subscribe({
      next: (result) => {
        this.busy.set(false);
        this.password = '';
        this.challengeId = result.challengeId;
      },
      error: () => this.fail('We could not verify those credentials. Check them or try again later.'),
    });
  }

  backToLogin(): void {
    this.resetMode.set(false);
    this.message.set('');
    this.error.set('');
  }

  private signedIn(session: AdminSession): void {
    this.auth.acceptSession(session.admin);
    this.busy.set(false);
    const destination = this.route.snapshot.queryParamMap.get('returnUrl') || '/dashboard';
    const target = destination.startsWith('/') && !destination.startsWith('//')
      ? destination
      : '/dashboard';
    void this.router.navigateByUrl(target);
  }

  private fail(message: string): void {
    this.busy.set(false);
    this.error.set(message);
  }
}

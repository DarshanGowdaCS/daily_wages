import { Component, inject, signal } from '@angular/core';
import { filter } from 'rxjs';
import { NavigationEnd } from '@angular/router';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { NgIcon, provideIcons } from '@ng-icons/core';
import {
  lucideActivity,
  lucideBriefcase,
  lucideChevronDown,
  lucideCreditCard,
  lucideFileText,
  lucideLayoutDashboard,
  lucideLogOut,
  lucideMenu,
  lucideSettings,
  lucideShieldCheck,
  lucideTrendingUp,
  lucideUndo2,
  lucideUsers,
  lucideWrench,
  lucideX,
} from '@ng-icons/lucide';
import { Router, RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { AuthService } from '../core/auth.service';
import { AdminApi } from '../core/admin-api';

interface NavigationItem {
  label: string;
  path: string;
  icon: string;
  permission: string;
}

@Component({
  selector: 'app-admin-shell',
  imports: [NgIcon, RouterLink, RouterLinkActive, RouterOutlet],
  providers: [
    provideIcons({
      lucideActivity,
      lucideBriefcase,
      lucideChevronDown,
      lucideCreditCard,
      lucideFileText,
      lucideLayoutDashboard,
      lucideLogOut,
      lucideMenu,
      lucideSettings,
      lucideShieldCheck,
      lucideTrendingUp,
      lucideUndo2,
      lucideUsers,
      lucideWrench,
      lucideX,
    }),
  ],
  templateUrl: './admin-shell.html',
  styleUrl: './admin-shell.css',
})
export class AdminShell {
  private readonly auth = inject(AuthService);
  private readonly api = inject(AdminApi);
  private readonly router = inject(Router);
  readonly user = this.auth.user;
  readonly mobileNavOpen = signal(false);
  readonly pageTitle = signal('Platform overview');
  readonly busy = signal(false);
  readonly nav: NavigationItem[] = [
    {
      label: 'Overview',
      path: '/dashboard',
      icon: 'lucideLayoutDashboard',
      permission: 'dashboard.read',
    },
    { label: 'Workers', path: '/workers', icon: 'lucideUsers', permission: 'workers.read' },
    {
      label: 'Business users',
      path: '/business-users',
      icon: 'lucideBriefcase',
      permission: 'businesses.read',
    },
    { label: 'Skills', path: '/skills', icon: 'lucideWrench', permission: 'skills.read' },
    {
      label: 'Subscriptions',
      path: '/subscriptions',
      icon: 'lucideShieldCheck',
      permission: 'subscriptions.read',
    },
    { label: 'Payments', path: '/payments', icon: 'lucideCreditCard', permission: 'payments.read' },
    { label: 'Refunds', path: '/refunds', icon: 'lucideUndo2', permission: 'payments.read' },
    { label: 'Revenue', path: '/revenue', icon: 'lucideTrendingUp', permission: 'reports.revenue' },
    {
      label: 'Plans',
      path: '/plans',
      icon: 'lucideSettings',
      permission: 'subscriptions.read',
    },
    { label: 'Audit logs', path: '/audit-logs', icon: 'lucideFileText', permission: 'audit.read' },
  ];

  constructor() {
    this.router.events
      .pipe(
        filter((event): event is NavigationEnd => event instanceof NavigationEnd),
        takeUntilDestroyed(),
      )
      .subscribe((event) => {
        const path = event.urlAfterRedirects.split('?')[0];
        this.pageTitle.set(this.nav.find((item) => item.path === path)?.label ?? 'Settings');
      });
  }

  canSee(permission: string): boolean {
    const current = this.user();
    return (
      !!current && (current.role === 'super_admin' || current.permissions.includes(permission))
    );
  }

  async logout(): Promise<void> {
    if (this.busy()) return;
    this.busy.set(true);
    try {
      await this.api.logout().toPromise();
    } catch {
      /* Local navigation always ends this UI session. */
    }
    this.auth.clear();
    this.busy.set(false);
    await this.router.navigateByUrl('/login');
  }
}

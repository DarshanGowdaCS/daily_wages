import { HttpErrorResponse } from '@angular/common/http';
import { DatePipe } from '@angular/common';
import { Component, computed, inject, signal } from '@angular/core';
import { NgIcon, provideIcons } from '@ng-icons/core';
import {
  lucideActivity, lucideBriefcase, lucideCircleAlert, lucideRefreshCw,
  lucideShieldCheck, lucideUsers, lucideWallet, lucideWifi,
} from '@ng-icons/lucide';
import { AdminApi, DashboardMetric, DashboardSummary } from '../core/admin-api';

const METRIC_META: Record<string, { icon: string; color: string }> = {
  workers_total: { icon: 'lucideUsers', color: 'blue' },
  businesses_total: { icon: 'lucideBriefcase', color: 'violet' },
  workers_available: { icon: 'lucideActivity', color: 'green' },
  workers_unavailable: { icon: 'lucideUsers', color: 'slate' },
  subscriptions_active: { icon: 'lucideShieldCheck', color: 'green' },
  subscriptions_expired: { icon: 'lucideShieldCheck', color: 'orange' },
  verifications_pending: { icon: 'lucideCircleAlert', color: 'orange' },
  revenue_total_inr: { icon: 'lucideWallet', color: 'blue' },
};

@Component({
  selector: 'app-dashboard-page',
  imports: [NgIcon, DatePipe],
  providers: [provideIcons({ lucideActivity, lucideBriefcase, lucideCircleAlert, lucideRefreshCw, lucideShieldCheck, lucideUsers, lucideWallet, lucideWifi })],
  templateUrl: './dashboard-page.html',
  styleUrl: './dashboard-page.css',
})
export class DashboardPage {
  private readonly api = inject(AdminApi);
  readonly days = signal(30);
  readonly loading = signal(true);
  readonly error = signal('');
  readonly summary = signal<DashboardSummary | null>(null);
  readonly metrics = computed(() => this.summary()?.metrics.map((metric) => ({
    ...metric,
    icon: METRIC_META[metric.key]?.icon ?? 'lucideActivity',
    color: METRIC_META[metric.key]?.color ?? 'slate',
    formatted: this.formatMetric(metric),
  })) ?? []);
  readonly maxWorkers = computed(() => Math.max(1, ...(this.summary()?.workerGrowth.map((point) => point.count) ?? [])));
  readonly maxRevenue = computed(() => Math.max(1, ...(this.summary()?.subscriptionRevenue.map((point) => point.amountInr) ?? [])));

  constructor() { this.load(); }

  setRange(value: string): void {
    this.days.set(Number(value));
    this.load();
  }

  load(): void {
    this.loading.set(true);
    this.error.set('');
    const to = new Date();
    const from = new Date(to);
    from.setDate(to.getDate() - this.days());
    this.api.dashboard(from.toISOString(), to.toISOString()).subscribe({
      next: (data) => { this.summary.set(data); this.loading.set(false); },
      error: (error: unknown) => {
        this.summary.set(null);
        this.error.set(error instanceof HttpErrorResponse && error.status === 0
          ? 'The admin API is not reachable. Connect the secure admin backend and try again.'
          : 'Dashboard data could not be loaded. Your session may have expired or this account may not have access.');
        this.loading.set(false);
      },
    });
  }

  private formatMetric(metric: DashboardMetric): string {
    return metric.key === 'revenue_total_inr'
      ? new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', maximumFractionDigits: 0 }).format(metric.value)
      : new Intl.NumberFormat('en-IN').format(metric.value);
  }
}

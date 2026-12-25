import { HttpErrorResponse } from '@angular/common/http';
import { DecimalPipe } from '@angular/common';
import { Component, DestroyRef, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute } from '@angular/router';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { NgIcon, provideIcons } from '@ng-icons/core';
import { lucideChevronLeft, lucideChevronRight, lucideRefreshCw, lucideSearch } from '@ng-icons/lucide';
import { AdminApi, PageResult } from '../core/admin-api';
import { AuthService } from '../core/auth.service';

interface Column { key: string; label: string; }
interface Filter { key: string; label: string; options: Array<{ value: string; label: string }>; }
interface ResourceConfig { title: string; endpoint: string; description: string; columns: Column[]; filters: Filter[]; statusActions?: boolean; writeAction?: string; }

@Component({
  selector: 'app-records-page',
  imports: [FormsModule, NgIcon, DecimalPipe],
  providers: [provideIcons({ lucideChevronLeft, lucideChevronRight, lucideRefreshCw, lucideSearch })],
  templateUrl: './records-page.html',
  styleUrl: './records-page.css',
})
export class RecordsPage {
  private readonly api = inject(AdminApi);
  private readonly auth = inject(AuthService);
  readonly acting = signal('');
  private readonly route = inject(ActivatedRoute);
  private readonly destroyRef = inject(DestroyRef);
  readonly config = signal<ResourceConfig | null>(null);
  readonly result = signal<PageResult<Record<string, unknown>> | null>(null);
  readonly loading = signal(true);
  readonly error = signal('');
  readonly search = signal('');
  readonly filters = signal<Record<string, string>>({});
  readonly cursors = signal<Array<string | undefined>>([undefined]);
  readonly pageIndex = signal(0);

  constructor() {
    this.route.data.pipe(takeUntilDestroyed(this.destroyRef)).subscribe((data) => {
      this.config.set(data['resource'] as ResourceConfig);
      this.search.set('');
      this.filters.set({});
      this.cursors.set([undefined]);
      this.pageIndex.set(0);
      this.load();
    });
  }

  load(): void {
    const config = this.config();
    if (!config) return;
    this.loading.set(true);
    this.error.set('');
    this.api.list<Record<string, unknown>>(config.endpoint, {
      search: this.search().trim() || undefined,
      cursor: this.cursors()[this.pageIndex()],
      filters: this.filters(),
    }).subscribe({
      next: (page) => { this.result.set(page); this.loading.set(false); },
      error: (error: unknown) => {
        this.result.set(null);
        this.error.set(error instanceof HttpErrorResponse && error.status === 0
          ? 'The admin API is not reachable. No local or sample records are shown.'
          : 'Records could not be loaded. Check your access and try again.');
        this.loading.set(false);
      },
    });
  }

  canChangeStatus(): boolean {
    const config = this.config();
    const user = this.auth.user();
    if (!config?.statusActions || !user) return false;
    const permission = `${config.endpoint}.write`;
    return user.role === 'super_admin' || user.permissions.includes(permission);
  }

  toggleStatus(item: Record<string, unknown>): void {
    const config = this.config();
    const id = String(item['id'] ?? '');
    if (!config || !id || this.acting()) return;
    const block = item['accountStatus'] !== 'blocked';
    const who = String(item['displayName'] ?? item['businessName'] ?? 'this account');
    if (!window.confirm(`${block ? 'Block' : 'Unblock'} ${who}? ${block ? 'They will be signed out and unable to sign in.' : ''}`)) return;
    this.acting.set(id);
    this.api.setAccountStatus(config.endpoint, id, block ? 'blocked' : 'active').subscribe({
      next: () => { this.acting.set(''); this.load(); },
      error: () => { this.acting.set(''); this.error.set('The account status could not be changed. Check your access and try again.'); },
    });
  }

  setFilter(key: string, value: string): void {
    this.filters.set({ ...this.filters(), [key]: value });
    this.cursors.set([undefined]);
    this.pageIndex.set(0);
    this.load();
  }

  next(): void {
    const cursor = this.result()?.nextCursor;
    if (!cursor) return;
    const nextIndex = this.pageIndex() + 1;
    this.cursors.set([...this.cursors().slice(0, nextIndex), cursor]);
    this.pageIndex.set(nextIndex);
    this.load();
  }

  previous(): void {
    if (this.pageIndex() < 1) return;
    this.pageIndex.update((index) => index - 1);
    this.load();
  }

  display(value: unknown): string {
    if (value == null || value === '') return '—';
    if (typeof value === 'boolean') return value ? 'Yes' : 'No';
    if (Array.isArray(value)) return value.join(', ');
    if (typeof value === 'object') return JSON.stringify(value);
    return String(value);
  }

  statusClass(value: unknown): string {
    const status = String(value ?? '').toLowerCase();
    if (['active', 'available', 'approved', 'paid', 'enabled'].includes(status)) return 'status good';
    if (['blocked', 'rejected', 'expired', 'failed', 'disabled'].includes(status)) return 'status bad';
    if (['pending', 'review', 'paymentpending'].includes(status)) return 'status pending';
    return 'status neutral';
  }
}

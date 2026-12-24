import { HttpErrorResponse } from '@angular/common/http';
import { DecimalPipe } from '@angular/common';
import { Component, DestroyRef, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute } from '@angular/router';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { NgIcon, provideIcons } from '@ng-icons/core';
import { lucideChevronLeft, lucideChevronRight, lucideRefreshCw, lucideSearch } from '@ng-icons/lucide';
import { AdminApi, PageResult } from '../core/admin-api';

interface Column { key: string; label: string; }
interface Filter { key: string; label: string; options: Array<{ value: string; label: string }>; }
interface ResourceConfig { title: string; endpoint: string; description: string; columns: Column[]; filters: Filter[]; }

@Component({
  selector: 'app-records-page',
  imports: [FormsModule, NgIcon, DecimalPipe],
  providers: [provideIcons({ lucideChevronLeft, lucideChevronRight, lucideRefreshCw, lucideSearch })],
  templateUrl: './records-page.html',
  styleUrl: './records-page.css',
})
export class RecordsPage {
  private readonly api = inject(AdminApi);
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

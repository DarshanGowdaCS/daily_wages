import { HttpErrorResponse } from '@angular/common/http';
import { Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { NgIcon, provideIcons } from '@ng-icons/core';
import {
  lucideAlertCircle,
  lucideCheck,
  lucidePlus,
  lucideRefreshCw,
  lucideSearch,
  lucideX,
} from '@ng-icons/lucide';
import { AdminApi, AdminPlan, BillingProvider, PageResult, PlanVersion } from '../core/admin-api';
import { AuthService } from '../core/auth.service';

const PLAN_ID = /^[a-z][a-z0-9_]{1,39}$/;
const PRODUCT_ID = /^[A-Za-z0-9._-]{1,120}$/;

@Component({
  selector: 'app-plans-page',
  imports: [FormsModule, NgIcon],
  providers: [
    provideIcons({ lucideAlertCircle, lucideCheck, lucidePlus, lucideRefreshCw, lucideSearch, lucideX }),
  ],
  templateUrl: './plans-page.html',
  // The list, notice and dialog share the skills page look.
  styleUrl: './skills-page.css',
  styles: [
    `
      .history {
        min-height: 28px;
        padding: 0 9px;
        border: 1px solid #e0e6ed;
        border-radius: 5px;
        background: white;
        color: #53657b;
        font-size: 9px;
        font-weight: 650;
      }
      .hint {
        margin: 10px 0;
        color: #718094;
        font-size: 10px;
        line-height: 1.5;
      }
      .benefits {
        width: 100%;
        box-sizing: border-box;
        padding: 10px 12px;
        border: 1px solid #d1d5db;
        border-radius: 10px;
        font: inherit;
        resize: vertical;
      }
    `,
  ],
})
export class PlansPage {
  private readonly api = inject(AdminApi);
  private readonly auth = inject(AuthService);
  private loadSequence = 0;
  readonly canWrite = computed(() => {
    const user = this.auth.user();
    return user?.role === 'super_admin' || !!user?.permissions.includes('subscriptions.write');
  });
  readonly result = signal<PageResult<AdminPlan> | null>(null);
  readonly loading = signal(true);
  readonly saving = signal(false);
  readonly error = signal('');
  readonly notice = signal('');
  readonly modalOpen = signal(false);
  readonly editing = signal(false);
  readonly search = signal('');
  readonly status = signal('');
  readonly pageIndex = signal(0);
  readonly cursors = signal<Array<string | undefined>>([undefined]);
  id = '';
  name = '';
  priceInr: number | null = 0;
  durationDays: number | null = 30;
  /** Empty means no limit. */
  contactLimit: number | null = null;
  benefits = '';
  recommended = false;
  isActive = true;
  displayOrder: number | null = 0;
  description = '';
  billingProvider: BillingProvider = 'default';
  googleProductId = '';
  appleProductId = '';
  readonly history = signal<{ plan: AdminPlan; items: PlanVersion[] } | null>(null);
  readonly historyError = signal('');

  constructor() {
    this.load();
  }

  load(): void {
    const sequence = ++this.loadSequence;
    this.loading.set(true);
    this.error.set('');
    this.api.list<AdminPlan>('plans', {
      search: this.search().trim() || undefined,
      cursor: this.cursors()[this.pageIndex()],
      filters: { status: this.status() },
    }).subscribe({
      next: (result) => {
        if (sequence !== this.loadSequence) return;
        this.result.set(result);
        this.loading.set(false);
      },
      error: (error: unknown) => {
        if (sequence !== this.loadSequence) return;
        this.result.set(null);
        this.error.set(
          error instanceof HttpErrorResponse && error.status === 0
            ? 'The plans API is unavailable. No sample plans are displayed.'
            : 'The plans could not be loaded. Check your access and try again.',
        );
        this.loading.set(false);
      },
    });
  }

  applyFilters(): void {
    this.pageIndex.set(0);
    this.cursors.set([undefined]);
    this.load();
  }

  next(): void {
    const cursor = this.result()?.nextCursor;
    if (cursor == null || this.loading()) return;
    const index = this.pageIndex() + 1;
    this.cursors.set([...this.cursors().slice(0, index), cursor]);
    this.pageIndex.set(index);
    this.load();
  }

  previous(): void {
    if (this.pageIndex() === 0 || this.loading()) return;
    this.pageIndex.update((index) => index - 1);
    this.load();
  }

  openCreate(): void {
    this.editing.set(false);
    this.id = '';
    this.name = '';
    this.priceInr = 0;
    this.durationDays = 30;
    this.contactLimit = null;
    this.benefits = '';
    this.recommended = false;
    this.isActive = true;
    this.displayOrder = 0;
    this.description = '';
    this.billingProvider = 'default';
    this.googleProductId = '';
    this.appleProductId = '';
    this.error.set('');
    this.modalOpen.set(true);
  }

  openEdit(plan: AdminPlan): void {
    this.editing.set(true);
    this.id = plan.id;
    this.name = plan.name;
    this.priceInr = plan.priceInr;
    this.durationDays = plan.durationDays;
    this.contactLimit = plan.contactLimit;
    this.benefits = plan.benefits.join('\n');
    this.recommended = plan.recommended;
    this.isActive = plan.isActive;
    this.displayOrder = plan.displayOrder;
    this.description = plan.description ?? '';
    this.billingProvider = plan.billingProvider ?? 'default';
    this.googleProductId = plan.googleProductId ?? '';
    this.appleProductId = plan.appleProductId ?? '';
    this.error.set('');
    this.modalOpen.set(true);
  }

  showHistory(plan: AdminPlan): void {
    this.historyError.set('');
    this.history.set({ plan, items: [] });
    this.api.planVersions(plan.id).subscribe({
      next: (out) => this.history.set({ plan, items: out.items }),
      error: () => this.historyError.set('The version history could not be loaded.'),
    });
  }

  private fields(): {
    name: string;
    priceInr: number;
    durationDays: number;
    contactLimit: number | null;
    benefits: string[];
    recommended: boolean;
    displayOrder: number;
    description: string | null;
    billingProvider: BillingProvider;
    googleProductId: string | null;
    appleProductId: string | null;
  } | null {
    const name = this.name.trim();
    const priceInr = Number(this.priceInr);
    const durationDays = Number(this.durationDays);
    const limit = this.contactLimit;
    const contactLimit = limit === null || (limit as unknown) === '' ? null : Number(limit);
    const displayOrder = Number(this.displayOrder);
    const description = this.description.trim() || null;
    const googleProductId = this.googleProductId.trim() || null;
    const appleProductId = this.appleProductId.trim() || null;
    const benefits = this.benefits
      .split('\n')
      .map((line) => line.trim())
      .filter(Boolean);
    const valid =
      name.length >= 1 &&
      name.length <= 80 &&
      (description === null || description.length <= 300) &&
      (googleProductId === null || PRODUCT_ID.test(googleProductId)) &&
      (appleProductId === null || PRODUCT_ID.test(appleProductId)) &&
      (this.billingProvider !== 'google_play' || googleProductId !== null) &&
      (this.billingProvider !== 'app_store' || appleProductId !== null) &&
      Number.isInteger(priceInr) &&
      priceInr >= 0 &&
      priceInr <= 1_000_000 &&
      Number.isInteger(durationDays) &&
      durationDays >= 1 &&
      durationDays <= 3660 &&
      (contactLimit === null ||
        (Number.isInteger(contactLimit) && contactLimit >= 1 && contactLimit <= 100_000)) &&
      benefits.length <= 10 &&
      benefits.every((line) => line.length <= 120) &&
      Number.isInteger(displayOrder) &&
      displayOrder >= 0 &&
      displayOrder <= 9999;
    if (!valid) return null;
    return {
      name,
      priceInr,
      durationDays,
      contactLimit,
      benefits,
      recommended: this.recommended,
      displayOrder,
      description,
      billingProvider: this.billingProvider,
      googleProductId,
      appleProductId,
    };
  }

  save(): void {
    if (this.saving()) return;
    const fields = this.fields();
    if (!fields) {
      this.error.set(
        'Check the values: a name, a whole-number price and duration, a contact limit of 1 or more (or empty for no limit), up to 10 benefits of 120 characters, a display order from 0 to 9999, a description under 300 characters, and a product id for the store you choose.',
      );
      return;
    }
    if (!this.editing() && !PLAN_ID.test(this.id.trim())) {
      this.error.set(
        'The plan ID needs lowercase letters, digits or underscores, starting with a letter.',
      );
      return;
    }
    if (this.editing() && fields.recommended && !this.isActive) {
      this.error.set('An inactive plan cannot be recommended.');
      return;
    }
    this.saving.set(true);
    this.error.set('');
    const request = this.editing()
      ? this.api.updatePlan(this.id, { ...fields, isActive: this.isActive })
      : this.api.createPlan({ id: this.id.trim(), ...fields });
    request.subscribe({
      next: (plan) => {
        this.saving.set(false);
        this.modalOpen.set(false);
        const versioned = plan.version && plan.version > 1 ? ` (version ${plan.version})` : '';
        this.notice.set(
          `Saved ${plan.name}${versioned}. The change applies to new purchases only.` +
            (plan.warnings?.length ? ` ${plan.warnings.join(' ')}` : ''),
        );
        this.load();
      },
      error: (error: unknown) => {
        this.saving.set(false);
        this.error.set(
          error instanceof HttpErrorResponse && error.status === 409
            ? 'That plan ID already exists. Choose a unique ID.'
            : error instanceof HttpErrorResponse && error.status === 403
              ? 'Your administrator role cannot change plans.'
              : 'The plan could not be saved. Check the values and try again.',
        );
      },
    });
  }

  dismissNotice(): void {
    this.notice.set('');
  }
}

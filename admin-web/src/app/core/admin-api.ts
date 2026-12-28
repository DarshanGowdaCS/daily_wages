import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { Observable } from 'rxjs';

export type AdminRole = 'super_admin' | 'operations_admin' | 'finance_admin' | 'support_admin';

export interface AdminUser {
  id: string;
  email: string;
  displayName: string;
  role: AdminRole;
  permissions: string[];
}

export interface AdminSession {
  admin: AdminUser;
  expiresAt: string;
}

export interface LoginResult {
  mfaRequired: true;
  challengeId: string;
}

export interface DashboardMetric {
  key: string;
  label: string;
  value: number;
  changePercent?: number | null;
  trend?: 'up' | 'down' | 'flat';
}

export interface DashboardActivity {
  id: string;
  action: string;
  actor: string;
  target: string;
  at: string;
}

export interface DashboardSummary {
  metrics: DashboardMetric[];
  workerGrowth: Array<{ period: string; count: number }>;
  subscriptionRevenue: Array<{ period: string; amountInr: number }>;
  recentActivities: DashboardActivity[];
}

export interface PageResult<T> {
  items: T[];
  nextCursor: string | null;
  total: number;
}

export interface AdminSkill {
  id: string;
  names: { en: string; hi: string; kn: string; ta: string; te: string };
  category: string;
  displayOrder: number;
  isActive: boolean;
  mobileSupported: boolean;
  hasImage?: boolean;
  imageVersion?: string | null;
  createdAt?: string;
  updatedAt?: string;
}

export type BillingProvider = 'default' | 'razorpay' | 'google_play' | 'app_store';

export interface AdminPlan {
  id: string;
  name: string;
  description?: string | null;
  priceInr: number;
  currency?: string;
  durationDays: number;
  contactLimit: number | null;
  benefits: string[];
  recommended: boolean;
  isActive: boolean;
  displayOrder: number;
  version?: number;
  billingProvider?: BillingProvider;
  googleProductId?: string | null;
  appleProductId?: string | null;
  renewalType?: 'prepaid';
  warnings?: string[];
  updatedAt?: string;
}

export type AdminPlanChanges = Partial<Omit<AdminPlan, 'id' | 'updatedAt' | 'version' | 'warnings'>>;

export interface PlanVersion {
  version: number;
  current: boolean;
  effectiveFrom: string;
  name: string;
  description: string | null;
  priceInr: number;
  durationDays: number;
  contactLimit: number | null;
  benefits: string[];
}

export type PaymentStatus =
  | 'created'
  | 'pending'
  | 'processing'
  | 'paid'
  | 'failed'
  | 'cancelled'
  | 'refunded'
  | 'partially_refunded';

export interface AdminRefund {
  id: string;
  purchaseId: string;
  amountInr: number;
  status: 'requested' | 'processing' | 'processed' | 'failed';
  reason: string | null;
  providerRefundId: string | null;
  requestedAt: string;
  processedAt: string | null;
}

export interface PaymentDetail {
  reference: string;
  businessName: string;
  planName: string;
  planVersion: number;
  amountInr: number;
  currency: string;
  status: PaymentStatus;
  provider: string | null;
  providerRef: string | null;
  providerPaymentId: string | null;
  storeTransactionId: string | null;
  platform: string | null;
  refundedAmountInr: number;
  createdAt: string;
  settledAt: string | null;
  statusHistory: Array<{ status: string; at: string; reason: string | null }>;
  subscription: {
    id: string;
    startsAt: string;
    expiresAt: string;
    cancelledAt: string | null;
    cancelReason: string | null;
  } | null;
  refunds: AdminRefund[];
  events: Array<{ provider: string; type: string; outcome: string; detail: string | null; receivedAt: string }>;
  audit: Array<{ actor: string; action: string; at: string; detail: Record<string, unknown> | null }>;
}

export interface RevenueRow {
  grossInr: number;
  refundedInr: number;
  netInr: number;
  payments: number;
  refunds: number;
}

export interface RevenueReport {
  from: string;
  to: string;
  totals: Omit<RevenueRow, 'payments'> & { successfulPayments: number };
  daily: Array<RevenueRow & { period: string }>;
  monthly: Array<RevenueRow & { period: string }>;
  byPlan: Array<RevenueRow & { planId: string; planName: string }>;
}

const API = '/api/admin/v1';

@Injectable({ providedIn: 'root' })
export class AdminApi {
  private readonly http = inject(HttpClient);

  login(email: string, password: string): Observable<LoginResult> {
    return this.http.post<LoginResult>(
      `${API}/auth/login`,
      { email, password },
      { withCredentials: true },
    );
  }

  verifyMfa(challengeId: string, code: string): Observable<AdminSession> {
    return this.http.post<AdminSession>(
      `${API}/auth/mfa/verify`,
      { challengeId, code },
      { withCredentials: true },
    );
  }

  session(): Observable<AdminSession> {
    return this.http.get<AdminSession>(`${API}/auth/session`, { withCredentials: true });
  }

  logout(): Observable<void> {
    return this.http.post<void>(`${API}/auth/logout`, {}, { withCredentials: true });
  }

  requestPasswordReset(email: string): Observable<void> {
    return this.http.post<void>(`${API}/auth/password-reset`, { email });
  }

  dashboard(from: string, to: string): Observable<DashboardSummary> {
    const params = new HttpParams().set('from', from).set('to', to);
    return this.http.get<DashboardSummary>(`${API}/dashboard/summary`, {
      params,
      withCredentials: true,
    });
  }

  list<T>(
    resource: string,
    options: { search?: string; cursor?: string; filters?: Record<string, string> } = {},
  ): Observable<PageResult<T>> {
    let params = new HttpParams();
    if (options.search) params = params.set('search', options.search);
    if (options.cursor) params = params.set('cursor', options.cursor);
    for (const [key, value] of Object.entries(options.filters ?? {})) {
      if (value) params = params.set(key, value);
    }
    return this.http.get<PageResult<T>>(`${API}/${resource}`, { params, withCredentials: true });
  }

  setAccountStatus(
    resource: string,
    id: string,
    status: 'active' | 'blocked',
  ): Observable<{ id: string; accountStatus: string }> {
    return this.http.patch<{ id: string; accountStatus: string }>(
      `${API}/${resource}/${encodeURIComponent(id)}/status`,
      { status },
      { withCredentials: true },
    );
  }

  createSkill(
    value: Pick<AdminSkill, 'id' | 'names' | 'category' | 'displayOrder'>,
  ): Observable<AdminSkill> {
    return this.http.post<AdminSkill>(`${API}/skills`, value, { withCredentials: true });
  }

  updateSkill(
    id: string,
    value: Partial<Pick<AdminSkill, 'names' | 'category' | 'displayOrder' | 'isActive'>>,
  ): Observable<AdminSkill> {
    return this.http.patch<AdminSkill>(`${API}/skills/${encodeURIComponent(id)}`, value, {
      withCredentials: true,
    });
  }

  skillImageUrl(id: string, version?: string | null): string {
    const url = `${API}/skills/${encodeURIComponent(id)}/image`;
    return version ? `${url}?v=${encodeURIComponent(version)}` : url;
  }

  uploadSkillImage(id: string, file: File): Observable<{ skillId: string; hasImage: boolean }> {
    return this.http.put<{ skillId: string; hasImage: boolean }>(
      `${API}/skills/${encodeURIComponent(id)}/image`,
      file,
      { headers: { 'Content-Type': file.type }, withCredentials: true },
    );
  }

  createPlan(
    value: Pick<
      AdminPlan,
      | 'id'
      | 'name'
      | 'priceInr'
      | 'durationDays'
      | 'contactLimit'
      | 'benefits'
      | 'recommended'
      | 'displayOrder'
      | 'description'
      | 'billingProvider'
      | 'googleProductId'
      | 'appleProductId'
    >,
  ): Observable<AdminPlan> {
    return this.http.post<AdminPlan>(`${API}/plans`, value, { withCredentials: true });
  }

  updatePlan(id: string, value: AdminPlanChanges): Observable<AdminPlan> {
    return this.http.patch<AdminPlan>(`${API}/plans/${encodeURIComponent(id)}`, value, {
      withCredentials: true,
    });
  }

  planVersions(id: string): Observable<{ items: PlanVersion[] }> {
    return this.http.get<{ items: PlanVersion[] }>(
      `${API}/plans/${encodeURIComponent(id)}/versions`,
      { withCredentials: true },
    );
  }

  paymentDetail(reference: string): Observable<PaymentDetail> {
    return this.http.get<PaymentDetail>(`${API}/payments/${encodeURIComponent(reference)}`, {
      withCredentials: true,
    });
  }

  /** Omit the amount to refund whatever is left of the payment. */
  refundPayment(
    reference: string,
    value: { amountInr?: number; reason: string },
  ): Observable<{ refund: AdminRefund; manual?: boolean }> {
    return this.http.post<{ refund: AdminRefund; manual?: boolean }>(
      `${API}/payments/${encodeURIComponent(reference)}/refund`,
      value,
      { withCredentials: true },
    );
  }

  revokeSubscription(id: string, reason: string): Observable<{ ok: true }> {
    return this.http.post<{ ok: true }>(
      `${API}/subscriptions/${encodeURIComponent(id)}/revoke`,
      { reason },
      { withCredentials: true },
    );
  }

  revenue(from: string, to: string): Observable<RevenueReport> {
    const params = new HttpParams().set('from', from).set('to', to);
    return this.http.get<RevenueReport>(`${API}/revenue`, { params, withCredentials: true });
  }
}

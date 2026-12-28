import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { ActivatedRoute, convertToParamMap } from '@angular/router';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { AuthService } from '../core/auth.service';
import { PaymentDetailPage } from './payment-detail-page';
import { RevenuePage } from './revenue-page';

const detail = {
  reference: '11111111-1111-4111-8111-111111111111',
  businessName: 'Acme',
  planName: 'Monthly',
  planVersion: 1,
  amountInr: 199,
  currency: 'INR',
  status: 'paid',
  provider: 'razorpay',
  providerRef: null,
  providerPaymentId: 'pay_1',
  storeTransactionId: null,
  platform: null,
  refundedAmountInr: 0,
  createdAt: '2026-01-01T00:00:00.000Z',
  settledAt: '2026-01-01T00:01:00.000Z',
  statusHistory: [{ status: 'created', at: '2026-01-01T00:00:00.000Z', reason: null }],
  subscription: null,
  refunds: [],
  events: [],
  audit: [],
};
const URL = `/api/admin/v1/payments/${detail.reference}`;

function signIn(permissions: string[]) {
  TestBed.inject(AuthService).acceptSession({
    id: 'a1',
    email: 'fin@example.test',
    displayName: 'Fin',
    role: 'finance_admin',
    permissions,
  });
}

describe('PaymentDetailPage', () => {
  let http: HttpTestingController;

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [
        provideHttpClient(),
        provideHttpClientTesting(),
        {
          provide: ActivatedRoute,
          useValue: { snapshot: { paramMap: convertToParamMap({ ref: detail.reference }) } },
        },
      ],
    });
    http = TestBed.inject(HttpTestingController);
  });

  afterEach(() => http.verify());

  it('hides the refund form without the refund permission', () => {
    signIn(['payments.read']);
    const fixture = TestBed.createComponent(PaymentDetailPage);
    http.expectOne(URL).flush(detail);
    fixture.detectChanges();
    const text = (fixture.nativeElement as HTMLElement).textContent ?? '';
    expect(text).toContain('Monthly');
    expect(text).not.toContain('Review refund');
  });

  it('requires a reason and an explicit confirmation before refunding', () => {
    signIn(['payments.read', 'payments.refund']);
    const fixture = TestBed.createComponent(PaymentDetailPage);
    http.expectOne(URL).flush(detail);
    const page = fixture.componentInstance;

    page.reason = 'x';
    page.review();
    expect(page.error()).toContain('reason');
    expect(page.confirming()).toBe(false);

    page.amount = 500;
    page.reason = 'Duplicate charge';
    page.review();
    expect(page.error()).toContain('between 1 and 199');

    page.amount = 100;
    page.review();
    expect(page.confirming()).toBe(true);
    http.expectNone(`${URL}/refund`);

    page.submit();
    const req = http.expectOne(`${URL}/refund`);
    expect(req.request.body).toEqual({ amountInr: 100, reason: 'Duplicate charge' });
    req.flush({ refund: { id: 'r1' } });
    http.expectOne(URL).flush({ ...detail, status: 'partially_refunded', refundedAmountInr: 100 });
    expect(page.notice()).toContain('Refund requested');
    expect(page.remaining()).toBe(99);
  });

  it('refunds the full remainder when no amount is entered', () => {
    signIn(['payments.read', 'payments.refund']);
    const fixture = TestBed.createComponent(PaymentDetailPage);
    http.expectOne(URL).flush(detail);
    const page = fixture.componentInstance;
    page.reason = 'Customer request';
    page.review();
    page.submit();
    const req = http.expectOne(`${URL}/refund`);
    expect(req.request.body).toEqual({ reason: 'Customer request' });
    req.flush({ refund: { id: 'r1' }, manual: true });
    http.expectOne(URL).flush(detail);
    expect(page.notice()).toContain('store console');
  });

  it('shows a not-found message', () => {
    signIn(['payments.read']);
    const fixture = TestBed.createComponent(PaymentDetailPage);
    http.expectOne(URL).flush({}, { status: 404, statusText: 'Not Found' });
    expect(fixture.componentInstance.loadError()).toContain('not found');
  });
});

describe('RevenuePage', () => {
  let http: HttpTestingController;

  beforeEach(() => {
    TestBed.configureTestingModule({ providers: [provideHttpClient(), provideHttpClientTesting()] });
    http = TestBed.inject(HttpTestingController);
  });

  afterEach(() => http.verify());

  it('loads figures from the API and shows no sample data on failure', () => {
    const fixture = TestBed.createComponent(RevenuePage);
    const page = fixture.componentInstance;
    page.from = '2026-01-01';
    page.to = '2026-01-31';
    page.load();
    const reqs = http.match((r) => r.url === '/api/admin/v1/revenue');
    expect(reqs.length).toBe(2);
    const last = reqs[1];
    expect(last.request.params.get('from')).toBe('2026-01-01T00:00:00.000Z');
    expect(last.request.params.get('to')).toBe('2026-01-31T23:59:59.999Z');
    reqs[0].flush({}, { status: 500, statusText: 'Error' });
    last.flush({
      from: '',
      to: '',
      totals: { grossInr: 398, refundedInr: 100, netInr: 298, successfulPayments: 2, refunds: 1 },
      daily: [],
      monthly: [],
      byPlan: [],
    });
    fixture.detectChanges();
    expect(page.report()?.totals.netInr).toBe(298);
  });

  it('rejects an inverted date range without calling the API', () => {
    const fixture = TestBed.createComponent(RevenuePage);
    const page = fixture.componentInstance;
    http.expectOne((r) => r.url === '/api/admin/v1/revenue').flush({}, { status: 500, statusText: 'x' });
    page.from = '2026-02-01';
    page.to = '2026-01-01';
    page.load();
    http.expectNone((r) => r.url === '/api/admin/v1/revenue');
    expect(page.error()).toContain('valid date range');
  });
});

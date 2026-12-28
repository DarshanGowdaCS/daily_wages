import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { AuthService } from '../core/auth.service';
import { PlansPage } from './plans-page';

const plan = {
  id: 'monthly',
  name: 'Monthly',
  priceInr: 199,
  durationDays: 30,
  contactLimit: null,
  benefits: ['Call any worker', 'Cancel anytime'],
  recommended: false,
  isActive: true,
  displayOrder: 10,
};

describe('PlansPage', () => {
  let http: HttpTestingController;

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [provideHttpClient(), provideHttpClientTesting()],
    });
    http = TestBed.inject(HttpTestingController);
  });

  afterEach(() => http.verify());

  function open(permissions: string[]) {
    TestBed.inject(AuthService).acceptSession({
      id: 'a1',
      email: 'ops@example.test',
      displayName: 'Ops',
      role: 'finance_admin',
      permissions,
    });
    const fixture = TestBed.createComponent(PlansPage);
    http
      .expectOne((r) => r.url === '/api/admin/v1/plans')
      .flush({
        items: [plan],
        nextCursor: null,
        total: 1,
      });
    fixture.detectChanges();
    return fixture;
  }

  it('lists plans without edit controls for read-only admins', () => {
    const fixture = open(['subscriptions.read']);
    const text = (fixture.nativeElement as HTMLElement).textContent ?? '';
    expect(text).toContain('Monthly');
    expect(text).toContain('Unlimited');
    expect((fixture.nativeElement as HTMLElement).querySelector('button.edit')).toBeNull();
  });

  it('sends filters and follows pagination cursors', () => {
    const fixture = open(['subscriptions.read']);
    const page = fixture.componentInstance;
    page.search.set(' Month ');
    page.status.set('active');
    page.applyFilters();
    const first = http.expectOne((r) => r.url === '/api/admin/v1/plans');
    expect(first.request.params.get('search')).toBe('Month');
    expect(first.request.params.get('status')).toBe('active');
    first.flush({ items: [plan], nextCursor: '1', total: 2 });
    fixture.detectChanges();
    expect((fixture.nativeElement as HTMLElement).textContent).toContain('Page 1');
    page.next();
    const second = http.expectOne((r) => r.url === '/api/admin/v1/plans');
    expect(second.request.params.get('cursor')).toBe('1');
    second.flush({ items: [{ ...plan, id: 'annual' }], nextCursor: null, total: 2 });
    fixture.detectChanges();
    expect((fixture.nativeElement as HTMLElement).textContent).toContain('Page 2');
    page.previous();
    const previous = http.expectOne((r) => r.url === '/api/admin/v1/plans');
    expect(previous.request.params.has('cursor')).toBe(false);
    previous.flush({ items: [plan], nextCursor: '1', total: 2 });
  });

  it('ignores a stale response after applying another filter', () => {
    const fixture = open(['subscriptions.read']);
    const page = fixture.componentInstance;
    page.search.set('first');
    page.applyFilters();
    const first = http.expectOne((r) => r.params.get('search') === 'first');
    page.search.set('second');
    page.applyFilters();
    const second = http.expectOne((r) => r.params.get('search') === 'second');
    second.flush({ items: [{ ...plan, name: 'Second' }], nextCursor: null, total: 1 });
    first.flush({ items: [{ ...plan, name: 'First' }], nextCursor: null, total: 1 });
    expect(page.result()?.items[0].name).toBe('Second');
  });

  it('saves edits with a PATCH of the changed plan only', () => {
    const fixture = open(['subscriptions.read', 'subscriptions.write']);
    const page = fixture.componentInstance;
    page.openEdit(plan);
    page.priceInr = 249;
    page.contactLimit = 50;
    page.benefits = 'One\n\n Two ';
    page.save();

    const req = http.expectOne('/api/admin/v1/plans/monthly');
    expect(req.request.method).toBe('PATCH');
    expect(req.request.body).toEqual({
      name: 'Monthly',
      priceInr: 249,
      durationDays: 30,
      contactLimit: 50,
      benefits: ['One', 'Two'],
      recommended: false,
      displayOrder: 10,
      description: null,
      billingProvider: 'default',
      googleProductId: null,
      appleProductId: null,
      isActive: true,
    });
    req.flush({ ...plan, priceInr: 249, version: 2 });
    http
      .expectOne((r) => r.url === '/api/admin/v1/plans')
      .flush({ items: [], nextCursor: null, total: 0 });
    expect(page.notice()).toContain('new purchases only');
    expect(page.notice()).toContain('version 2');
  });

  it('shows the store price warning returned by the server', () => {
    const fixture = open(['subscriptions.write']);
    const page = fixture.componentInstance;
    page.openEdit({ ...plan, googleProductId: 'zludo_monthly' });
    page.priceInr = 299;
    page.save();
    const req = http.expectOne('/api/admin/v1/plans/monthly');
    expect(req.request.body.googleProductId).toBe('zludo_monthly');
    req.flush({ ...plan, priceInr: 299, version: 2, warnings: ['Update the store product to match.'] });
    http
      .expectOne((r) => r.url === '/api/admin/v1/plans')
      .flush({ items: [], nextCursor: null, total: 0 });
    expect(page.notice()).toContain('Update the store product');
  });

  it('requires a product id for a store plan and loads version history', () => {
    const fixture = open(['subscriptions.write']);
    const page = fixture.componentInstance;
    page.openEdit(plan);
    page.billingProvider = 'google_play';
    page.save();
    expect(page.error()).toContain('Check the values');
    http.expectNone('/api/admin/v1/plans/monthly');

    page.showHistory(plan);
    http.expectOne('/api/admin/v1/plans/monthly/versions').flush({
      items: [{ version: 1, current: true, effectiveFrom: '2026-01-01', name: 'Monthly', description: null, priceInr: 199, durationDays: 30, contactLimit: null, benefits: [] }],
    });
    expect(page.history()?.items.length).toBe(1);
  });

  it('does not send invalid values or an inactive recommended plan', () => {
    const fixture = open(['subscriptions.write']);
    const page = fixture.componentInstance;
    page.openEdit(plan);
    page.priceInr = -5;
    page.save();
    expect(page.error()).toContain('Check the values');

    page.priceInr = 199;
    page.recommended = true;
    page.isActive = false;
    page.save();
    expect(page.error()).toContain('inactive plan cannot be recommended');
    http.expectNone('/api/admin/v1/plans/monthly');
  });
});

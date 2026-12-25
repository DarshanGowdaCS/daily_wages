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
      isActive: true,
    });
    req.flush({ ...plan, priceInr: 249 });
    http
      .expectOne((r) => r.url === '/api/admin/v1/plans')
      .flush({ items: [], nextCursor: null, total: 0 });
    expect(page.notice()).toContain('new purchases only');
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

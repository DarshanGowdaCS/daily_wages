import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { AdminApi } from './admin-api';

describe('AdminApi', () => {
  let api: AdminApi;
  let http: HttpTestingController;

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [provideHttpClient(), provideHttpClientTesting()],
    });
    api = TestBed.inject(AdminApi);
    http = TestBed.inject(HttpTestingController);
  });

  afterEach(() => http.verify());

  it('uses MFA challenge login without exposing password in query params', () => {
    api.login('admin@example.test', 'not-a-real-password').subscribe();
    const req = http.expectOne('/api/admin/v1/auth/login');
    expect(req.request.method).toBe('POST');
    expect(req.request.body).toEqual({
      email: 'admin@example.test',
      password: 'not-a-real-password',
    });
    expect(req.request.params.keys()).toHaveLength(0);
    expect(req.request.withCredentials).toBe(true);
    req.flush({ mfaRequired: true, challengeId: 'challenge-1' });
  });

  it('requests real dashboard metrics with date range filters', () => {
    api.dashboard('2026-01-01T00:00:00.000Z', '2026-01-31T00:00:00.000Z').subscribe();
    const req = http.expectOne((request) => request.url === '/api/admin/v1/dashboard/summary');
    expect(req.request.params.get('from')).toBe('2026-01-01T00:00:00.000Z');
    expect(req.request.params.get('to')).toBe('2026-01-31T00:00:00.000Z');
    req.flush({ metrics: [], workerGrowth: [], subscriptionRevenue: [], recentActivities: [] });
  });

  it('creates catalog entries without client-controlled mobile support flags', () => {
    api
      .createSkill({
        id: 'electrician',
        names: {
          en: 'Electrician',
          hi: 'इलेक्ट्रीशियन',
          kn: 'ಎಲೆಕ್ಟ್ರಿಷಿಯನ್',
          ta: 'எலக்ட்ரீஷியன்',
          te: 'ఎలక్ట్రీషియన్',
        },
        category: 'trades',
        displayOrder: 10,
      })
      .subscribe();
    const req = http.expectOne('/api/admin/v1/skills');
    expect(req.request.method).toBe('POST');
    expect(req.request.body.mobileSupported).toBeUndefined();
    expect(req.request.withCredentials).toBe(true);
    req.flush({ id: 'electrician', mobileSupported: true });
  });

  it('only allows mutable skill fields in a patch contract', () => {
    api.updateSkill('electrician', { isActive: false }).subscribe();
    const req = http.expectOne('/api/admin/v1/skills/electrician');
    expect(req.request.method).toBe('PATCH');
    expect(req.request.body).toEqual({ isActive: false });
    req.flush({ id: 'electrician', isActive: false });
  });

  it('uploads a skill image as the raw file with its own type', () => {
    const file = new File([new Uint8Array([0x89, 0x50, 0x4e, 0x47])], 'a.png', {
      type: 'image/png',
    });
    api.uploadSkillImage('electrician', file).subscribe();
    const req = http.expectOne('/api/admin/v1/skills/electrician/image');
    expect(req.request.method).toBe('PUT');
    expect(req.request.body).toBe(file);
    expect(req.request.headers.get('Content-Type')).toBe('image/png');
    expect(req.request.withCredentials).toBe(true);
    req.flush({ skillId: 'electrician', hasImage: true });
  });

  it('creates and updates plans through the plans endpoints', () => {
    api
      .createPlan({
        id: 'monthly',
        name: 'Monthly',
        priceInr: 199,
        durationDays: 30,
        contactLimit: null,
        benefits: ['Call any worker'],
        recommended: false,
        displayOrder: 10,
      })
      .subscribe();
    const create = http.expectOne('/api/admin/v1/plans');
    expect(create.request.method).toBe('POST');
    expect(create.request.withCredentials).toBe(true);
    create.flush({ id: 'monthly' });

    api.updatePlan('monthly', { priceInr: 249 }).subscribe();
    const update = http.expectOne('/api/admin/v1/plans/monthly');
    expect(update.request.method).toBe('PATCH');
    expect(update.request.body).toEqual({ priceInr: 249 });
    update.flush({ id: 'monthly' });
  });
});

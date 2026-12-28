import { Routes } from '@angular/router';
import { LoginPage } from './auth/login-page';
import { adminGuard } from './core/auth.guard';
import { permissionGuard } from './core/permission.guard';
import { DashboardPage } from './dashboard/dashboard-page';
import { AccessDeniedPage } from './layout/access-denied-page';
import { AdminShell } from './layout/admin-shell';
import { RecordsPage } from './management/records-page';
import { PaymentDetailPage } from './management/payment-detail-page';
import { RevenuePage } from './management/revenue-page';
import { PlansPage } from './management/plans-page';
import { SkillsPage } from './management/skills-page';

const options = (values: string[]) =>
  values.map((value) => ({ value, label: value.replaceAll('_', ' ') }));
const resource = (
  title: string,
  endpoint: string,
  description: string,
  fields: Array<[string, string]>,
  filters: Array<[string, string, string[]]> = [],
  statusActions = false,
  extra: { link?: { column: string; base: string; idKey: string }; revokeAction?: boolean } = {},
) => ({
  title,
  endpoint,
  description,
  statusActions,
  ...extra,
  columns: fields.map(([key, label]) => ({ key, label })),
  filters: filters.map(([key, label, values]) => ({ key, label, options: options(values) })),
});

export const routes: Routes = [
  { path: 'login', component: LoginPage, title: 'Sign in · Zludo Admin' },
  {
    path: '',
    component: AdminShell,
    canActivate: [adminGuard],
    children: [
      {
        path: 'dashboard',
        component: DashboardPage,
        canActivate: [permissionGuard],
        data: { permission: 'dashboard.read' },
        title: 'Overview · Zludo Admin',
      },
      {
        path: 'workers',
        component: RecordsPage,
        canActivate: [permissionGuard],
        data: {
          permission: 'workers.read',
          resource: resource(
            'Workers',
            'workers',
            'Search and review worker accounts with minimized personal data.',
            [
              ['displayName', 'Worker'],
              ['phone', 'Phone'],
              ['skillNames', 'Skills'],
              ['region', 'Area (approx.)'],
              ['availabilityStatus', 'Availability'],
              ['accountStatus', 'Account'],
              ['registeredAt', 'Registered'],
            ],
            [
              ['availability', 'Availability', ['available', 'unavailable']],
              ['accountStatus', 'Account status', ['active', 'blocked']],
            ],
            true,
          ),
        },
        title: 'Workers · Zludo Admin',
      },
      {
        path: 'business-users',
        component: RecordsPage,
        canActivate: [permissionGuard],
        data: {
          permission: 'businesses.read',
          resource: resource(
            'Business users',
            'businesses',
            'Review business accounts, subscription state, and registration details.',
            [
              ['businessName', 'Business'],
              ['phone', 'Phone'],
              ['subscriptionStatus', 'Subscription'],
              ['accountStatus', 'Account'],
              ['registeredAt', 'Registered'],
            ],
            [
              ['subscriptionStatus', 'Subscription', ['active', 'expired', 'not_subscribed']],
              ['accountStatus', 'Account status', ['active', 'blocked']],
            ],
            true,
          ),
        },
        title: 'Business users · Zludo Admin',
      },
      {
        path: 'skills',
        component: SkillsPage,
        canActivate: [permissionGuard],
        data: { permission: 'skills.read' },
        title: 'Skills · Zludo Admin',
      },
      {
        path: 'subscriptions',
        component: RecordsPage,
        canActivate: [permissionGuard],
        data: {
          permission: 'subscriptions.read',
          resource: resource(
            'Subscriptions',
            'subscriptions',
            'Review current plan entitlements and expiry from the shared backend.',
            [
              ['businessName', 'Business'],
              ['planName', 'Plan'],
              ['status', 'Status'],
              ['expiresAt', 'Expires'],
              ['contactsRemaining', 'Contacts left'],
            ],
            [['status', 'Status', ['active', 'expired', 'cancelled', 'revoked', 'refunded']]],
            false,
            { revokeAction: true },
          ),
        },
        title: 'Subscriptions · Zludo Admin',
      },
      {
        path: 'payments',
        component: RecordsPage,
        canActivate: [permissionGuard],
        data: {
          permission: 'payments.read',
          resource: resource(
            'Payments',
            'payments',
            'Payment records confirmed by the payment service.',
            [
              ['reference', 'Reference'],
              ['businessName', 'Business'],
              ['planName', 'Plan'],
              ['amountInr', 'Amount (INR)'],
              ['provider', 'Provider'],
              ['status', 'Status'],
              ['createdAt', 'Date'],
            ],
            [
              [
                'status',
                'Status',
                ['created', 'pending', 'processing', 'paid', 'failed', 'cancelled', 'refunded', 'partially_refunded'],
              ],
              ['provider', 'Provider', ['razorpay', 'google_play', 'app_store']],
            ],
            false,
            { link: { column: 'reference', base: '/payments', idKey: 'reference' } },
          ),
        },
        title: 'Payments · Zludo Admin',
      },
      {
        path: 'payments/:ref',
        component: PaymentDetailPage,
        canActivate: [permissionGuard],
        data: { permission: 'payments.read' },
        title: 'Payment · Zludo Admin',
      },
      {
        path: 'refunds',
        component: RecordsPage,
        canActivate: [permissionGuard],
        data: {
          permission: 'payments.read',
          resource: resource(
            'Refunds',
            'refunds',
            'Refund requests and their outcome as confirmed by the provider.',
            [
              ['purchaseId', 'Payment'],
              ['businessName', 'Business'],
              ['amountInr', 'Amount (INR)'],
              ['status', 'Status'],
              ['reason', 'Reason'],
              ['requestedAt', 'Requested'],
            ],
            [['status', 'Status', ['requested', 'processing', 'processed', 'failed']]],
            false,
            { link: { column: 'purchaseId', base: '/payments', idKey: 'purchaseId' } },
          ),
        },
        title: 'Refunds · Zludo Admin',
      },
      {
        path: 'revenue',
        component: RevenuePage,
        canActivate: [permissionGuard],
        data: { permission: 'reports.revenue' },
        title: 'Revenue · Zludo Admin',
      },
      {
        path: 'plans',
        component: PlansPage,
        canActivate: [permissionGuard],
        data: { permission: 'subscriptions.read' },
        title: 'Plans · Zludo Admin',
      },
      {
        path: 'audit-logs',
        component: RecordsPage,
        canActivate: [permissionGuard],
        data: {
          permission: 'audit.read',
          resource: resource(
            'Audit logs',
            'audit-logs',
            'Review append-only administrative events and correlated requests.',
            [
              ['occurredAt', 'Time'],
              ['adminEmail', 'Administrator'],
              ['action', 'Action'],
              ['targetType', 'Resource'],
              ['targetId', 'Target ID'],
              ['correlationId', 'Request ID'],
            ],
            [['targetType', 'Resource', ['skill', 'plan', 'worker', 'business', 'admin']]],
          ),
        },
        title: 'Audit logs · Zludo Admin',
      },
      {
        path: 'access-denied',
        component: AccessDeniedPage,
        title: 'Access restricted · Zludo Admin',
      },
      { path: '', pathMatch: 'full', redirectTo: 'dashboard' },
    ],
  },
  { path: '**', redirectTo: 'dashboard' },
];

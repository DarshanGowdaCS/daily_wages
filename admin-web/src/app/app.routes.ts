import { Routes } from '@angular/router';
import { LoginPage } from './auth/login-page';
import { adminGuard } from './core/auth.guard';
import { permissionGuard } from './core/permission.guard';
import { DashboardPage } from './dashboard/dashboard-page';
import { AccessDeniedPage } from './layout/access-denied-page';
import { AdminShell } from './layout/admin-shell';
import { RecordsPage } from './management/records-page';
import { SkillsPage } from './management/skills-page';

const options = (values: string[]) =>
  values.map((value) => ({ value, label: value.replaceAll('_', ' ') }));
const resource = (
  title: string,
  endpoint: string,
  description: string,
  fields: Array<[string, string]>,
  filters: Array<[string, string, string[]]> = [],
) => ({
  title,
  endpoint,
  description,
  columns: fields.map(([key, label]) => ({ key, label })),
  filters: filters.map(([key, label, values]) => ({ key, label, options: options(values) })),
});

export const routes: Routes = [
  { path: 'login', component: LoginPage, title: 'Sign in · KaamNow Control' },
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
        title: 'Overview · KaamNow Control',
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
              ['skillNames', 'Skills'],
              ['region', 'Area'],
              ['availabilityStatus', 'Availability'],
              ['verificationStatus', 'Verification'],
              ['accountStatus', 'Account'],
              ['registeredAt', 'Registered'],
            ],
            [
              ['region', 'Location', []],
              ['skillId', 'Skill', []],
              ['availability', 'Availability', ['available', 'unavailable']],
              ['verificationStatus', 'Verification', ['pending', 'approved', 'rejected']],
              ['accountStatus', 'Account status', ['active', 'blocked']],
            ],
          ),
        },
        title: 'Workers · KaamNow Control',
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
              ['region', 'Area'],
              ['subscriptionStatus', 'Subscription'],
              ['accountStatus', 'Account'],
              ['registeredAt', 'Registered'],
            ],
            [
              ['subscriptionStatus', 'Subscription', ['active', 'expired', 'not_subscribed']],
              ['accountStatus', 'Account status', ['active', 'blocked']],
            ],
          ),
        },
        title: 'Business users · KaamNow Control',
      },
      {
        path: 'skills',
        component: SkillsPage,
        canActivate: [permissionGuard],
        data: { permission: 'skills.read' },
        title: 'Skills · KaamNow Control',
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
          ),
        },
        title: 'Subscriptions · KaamNow Control',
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
              ['amountInr', 'Amount (INR)'],
              ['status', 'Status'],
              ['createdAt', 'Date'],
            ],
          ),
        },
        title: 'Payments · KaamNow Control',
      },
      {
        path: 'app-config',
        component: RecordsPage,
        canActivate: [permissionGuard],
        data: {
          permission: 'config.read',
          resource: resource(
            'Mobile app configuration',
            'app-config',
            'Configure only capabilities already supported by the installed mobile app.',
            [
              ['key', 'Setting'],
              ['description', 'Description'],
              ['value', 'Current value'],
              ['updatedAt', 'Updated'],
            ],
          ),
        },
        title: 'App configuration · KaamNow Control',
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
          ),
        },
        title: 'Audit logs · KaamNow Control',
      },
      {
        path: 'admin-management',
        component: RecordsPage,
        canActivate: [permissionGuard],
        data: {
          permission: 'admins.read',
          resource: resource(
            'Admin management',
            'admins',
            'Review administrator access and assigned roles.',
            [
              ['email', 'Email'],
              ['displayName', 'Administrator'],
              ['role', 'Role'],
              ['status', 'Status'],
              ['lastLoginAt', 'Last sign in'],
            ],
          ),
        },
        title: 'Admin management · KaamNow Control',
      },
      {
        path: 'settings',
        component: RecordsPage,
        canActivate: [permissionGuard],
        data: {
          permission: 'settings.read',
          resource: resource('Settings', 'settings', 'Review platform-wide operational settings.', [
            ['key', 'Setting'],
            ['value', 'Value'],
            ['updatedAt', 'Updated'],
          ]),
        },
        title: 'Settings · KaamNow Control',
      },
      {
        path: 'access-denied',
        component: AccessDeniedPage,
        title: 'Access restricted · KaamNow Control',
      },
      { path: '', pathMatch: 'full', redirectTo: 'dashboard' },
    ],
  },
  { path: '**', redirectTo: 'dashboard' },
];

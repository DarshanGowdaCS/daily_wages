"use strict";

const ROLE_PERMISSIONS = Object.freeze({
  super_admin: Object.freeze(["*"]),
  operations_admin: Object.freeze([
    "dashboard.read",
    "workers.read",
    "workers.write",
    "businesses.read",
    "businesses.write",
    "verifications.write",
    "skills.read",
    "skills.write",
    "complaints.read",
    "complaints.write",
    "support.read",
    "support.write",
    "privacy.read",
    "privacy.write",
    "config.read",
    "audit.read",
  ]),
  finance_admin: Object.freeze([
    "dashboard.read",
    "subscriptions.read",
    "subscriptions.write",
    "payments.read",
    "payments.refund",
    "reports.revenue",
    "audit.read",
  ]),
  support_admin: Object.freeze([
    "dashboard.read",
    "workers.read",
    "businesses.read",
    "subscriptions.read",
    "complaints.read",
    "complaints.write",
    "support.read",
    "support.write",
    "privacy.read",
    "privacy.write",
  ]),
});

function permissionsFor(role, extra = []) {
  const base = ROLE_PERMISSIONS[role];
  if (!base) return [];
  if (role === "super_admin") return ["*"];
  return [...new Set([...base, ...extra])].sort();
}

function can(user, permission) {
  return (
    user?.role === "super_admin" ||
    user?.permissions?.includes("*") === true ||
    user?.permissions?.includes(permission) === true
  );
}

module.exports = { ROLE_PERMISSIONS, permissionsFor, can };

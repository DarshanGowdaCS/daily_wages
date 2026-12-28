"use strict";
// Chooses which subscription period governs a business right now. Both stores
// feed it the same plain records, so the rules live in one place.
//
// A purchase made while a plan is still running extends it: the newest live
// period governs (so renewing restores the contact allowance at once) and the
// reported expiry is the end of the whole run. If the newest period is refunded
// or revoked, the previous live period governs again.
//
// Each record: { id, planId, planName, startsAt, expiresAt, limit, contacted,
//                cancelledAt, cancelReason }   (times in epoch milliseconds)

function pickEntitlement(records, nowMs) {
  if (!records?.length) return null;
  const live = records.filter((s) => s.cancelledAt == null && s.expiresAt > nowMs);
  if (live.length) {
    const current = live.reduce((a, b) => (b.id > a.id ? b : a));
    const end = Math.max(...live.map((s) => s.expiresAt));
    return view(current, { expiresAt: end, cancelled: false });
  }
  const latest = records.reduce((a, b) => (b.id > a.id ? b : a));
  return view(latest, { expiresAt: latest.expiresAt, cancelled: latest.cancelledAt != null });
}

function view(s, { expiresAt, cancelled }) {
  return {
    id: s.id,
    planId: s.planId,
    planName: s.planName,
    startsAt: s.startsAt,
    expiresAt,
    limit: s.limit ?? null,
    cancelled,
    cancelReason: cancelled ? (s.cancelReason ?? null) : null,
    contacted: s.contacted,
  };
}

// Subscriptions whose periods join end to start with `target` (including itself).
// A worker already unlocked in any of them is not charged again on renewal.
function contiguousChain(records, target) {
  const live = records.filter((s) => s.cancelledAt == null && s.id <= target.id);
  const chain = new Map([[target.id, target]]);
  let start = target.startsAt;
  for (let grew = true; grew; ) {
    grew = false;
    for (const s of live) {
      if (!chain.has(s.id) && s.expiresAt >= start) {
        chain.set(s.id, s);
        start = Math.min(start, s.startsAt);
        grew = true;
      }
    }
  }
  return [...chain.keys()];
}

module.exports = { pickEntitlement, contiguousChain };

import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { AdminApi, RevenueReport } from '../core/admin-api';

const day = (d: Date) => d.toISOString().slice(0, 10);

@Component({
  selector: 'app-revenue-page',
  imports: [FormsModule],
  template: `
    <section class="rev">
      <div>
        <div class="eyebrow">FINANCE</div>
        <h1>Revenue</h1>
        <p class="hint">Collected payments by settlement day, less processed refunds. Figures come from the payment ledger.</p>
      </div>
      <form class="range" (ngSubmit)="load()">
        <label>From <input type="date" name="from" [(ngModel)]="from" required /></label>
        <label>To <input type="date" name="to" [(ngModel)]="to" required /></label>
        <button type="submit" [disabled]="loading()">Apply</button>
      </form>
      @if (error()) {
        <div class="notice error" role="alert">{{ error() }}</div>
      }
      @if (loading()) {
        <p>Loading revenue…</p>
      } @else if (report(); as r) {
        <div class="totals">
          <div><span>Gross</span><b>₹{{ r.totals.grossInr }}</b></div>
          <div><span>Refunded</span><b>₹{{ r.totals.refundedInr }}</b></div>
          <div><span>Net</span><b>₹{{ r.totals.netInr }}</b></div>
          <div><span>Successful payments</span><b>{{ r.totals.successfulPayments }}</b></div>
        </div>
        <section class="card">
          <h2>By plan</h2>
          <table><thead><tr><th>Plan</th><th>Payments</th><th>Gross</th><th>Refunded</th><th>Net</th></tr></thead><tbody>
            @for (row of r.byPlan; track row.planId) {
              <tr><td>{{ row.planName }}</td><td>{{ row.payments }}</td><td>₹{{ row.grossInr }}</td><td>₹{{ row.refundedInr }}</td><td>₹{{ row.netInr }}</td></tr>
            }
          </tbody></table>
        </section>
        <section class="card">
          <h2>Monthly</h2>
          <table><thead><tr><th>Month</th><th>Payments</th><th>Gross</th><th>Refunded</th><th>Net</th></tr></thead><tbody>
            @for (row of r.monthly; track row.period) {
              <tr><td>{{ row.period }}</td><td>{{ row.payments }}</td><td>₹{{ row.grossInr }}</td><td>₹{{ row.refundedInr }}</td><td>₹{{ row.netInr }}</td></tr>
            }
          </tbody></table>
        </section>
        <section class="card">
          <h2>Daily</h2>
          @if (r.daily.length === 0) {
            <p class="hint">No payments or refunds in this range.</p>
          } @else {
            <table><thead><tr><th>Day</th><th>Payments</th><th>Gross</th><th>Refunded</th><th>Net</th></tr></thead><tbody>
              @for (row of r.daily; track row.period) {
                <tr><td>{{ row.period }}</td><td>{{ row.payments }}</td><td>₹{{ row.grossInr }}</td><td>₹{{ row.refundedInr }}</td><td>₹{{ row.netInr }}</td></tr>
              }
            </tbody></table>
          }
        </section>
      }
    </section>
  `,
  styles: [
    `
      .rev { display: grid; gap: 16px; padding: 24px; max-width: 980px; }
      .eyebrow { color: #8490a0; font-size: 10px; font-weight: 700; letter-spacing: 0.08em; }
      h1 { margin: 4px 0; font-size: 22px; }
      h2 { margin: 0 0 10px; font-size: 14px; }
      .hint { margin: 0; color: #718094; font-size: 11px; }
      .range { display: flex; gap: 12px; align-items: flex-end; flex-wrap: wrap; }
      .range label { display: grid; gap: 4px; font-size: 11px; }
      input { padding: 7px 9px; border: 1px solid #d1d5db; border-radius: 6px; font: inherit; }
      button { padding: 7px 12px; border: 1px solid #245fc9; border-radius: 6px; background: #245fc9; color: #fff; cursor: pointer; }
      button:disabled { opacity: 0.5; }
      .notice.error { padding: 10px 12px; border-radius: 8px; background: #fff0ef; color: #b4514d; font-size: 12px; }
      .totals { display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 12px; }
      .totals div { display: grid; gap: 4px; padding: 14px; border: 1px solid #e4e9ef; border-radius: 10px; background: #fff; }
      .totals span { color: #8490a0; font-size: 10px; font-weight: 700; }
      .totals b { font-size: 20px; }
      .card { padding: 16px; border: 1px solid #e4e9ef; border-radius: 10px; background: #fff; }
      table { width: 100%; border-collapse: collapse; font-size: 11px; text-align: left; }
      th, td { padding: 7px 8px; border-top: 1px solid #f0f2f5; }
    `,
  ],
})
export class RevenuePage {
  private readonly api = inject(AdminApi);
  readonly report = signal<RevenueReport | null>(null);
  readonly loading = signal(true);
  readonly error = signal('');
  private sequence = 0;
  from = day(new Date(Date.now() - 30 * 86_400_000));
  to = day(new Date());

  constructor() {
    this.load();
  }

  load(): void {
    if (!this.from || !this.to || this.from > this.to) {
      this.error.set('Choose a valid date range.');
      this.loading.set(false);
      return;
    }
    this.loading.set(true);
    this.error.set('');
    // The end date is inclusive: send the last instant of that day.
    const sequence = ++this.sequence;
    this.api.revenue(`${this.from}T00:00:00.000Z`, `${this.to}T23:59:59.999Z`).subscribe({
      next: (r) => {
        if (sequence !== this.sequence) return;
        this.report.set(r);
        this.loading.set(false);
      },
      error: () => {
        if (sequence !== this.sequence) return;
        this.report.set(null);
        this.error.set('Revenue could not be loaded. The range may be over 400 days, or access is missing.');
        this.loading.set(false);
      },
    });
  }
}

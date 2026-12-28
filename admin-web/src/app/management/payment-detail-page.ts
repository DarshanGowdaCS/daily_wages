import { HttpErrorResponse } from '@angular/common/http';
import { DatePipe } from '@angular/common';
import { Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { AdminApi, PaymentDetail } from '../core/admin-api';
import { AuthService } from '../core/auth.service';

@Component({
  selector: 'app-payment-detail-page',
  imports: [FormsModule, RouterLink, DatePipe],
  template: `
    <section class="detail">
      <a routerLink="/payments" class="back">&larr; Payments</a>
      @if (loading()) {
        <p>Loading payment…</p>
      } @else if (loadError()) {
        <div class="notice error" role="alert">{{ loadError() }}</div>
      } @else if (payment(); as p) {
        <div class="head">
          <div>
            <div class="eyebrow">PAYMENT</div>
            <h1>{{ p.planName }} · ₹{{ p.amountInr }}</h1>
            <p class="ref">{{ p.reference }}</p>
          </div>
          <span class="badge">{{ label(p.status) }}</span>
        </div>

        @if (notice()) {
          <div class="notice ok" role="status">{{ notice() }}</div>
        }

        <dl class="facts">
          <div><dt>Business</dt><dd>{{ p.businessName }}</dd></div>
          <div><dt>Plan version</dt><dd>v{{ p.planVersion }}</dd></div>
          <div><dt>Provider</dt><dd>{{ p.provider ? label(p.provider) : '—' }}{{ p.platform ? ' · ' + p.platform : '' }}</dd></div>
          <div><dt>Provider reference</dt><dd>{{ p.providerPaymentId ?? p.providerRef ?? p.storeTransactionId ?? '—' }}</dd></div>
          <div><dt>Created</dt><dd>{{ p.createdAt | date: 'medium' }}</dd></div>
          <div><dt>Settled</dt><dd>{{ p.settledAt ? (p.settledAt | date: 'medium') : '—' }}</dd></div>
          <div><dt>Refunded</dt><dd>₹{{ p.refundedAmountInr }} of ₹{{ p.amountInr }}</dd></div>
          <div>
            <dt>Subscription</dt>
            <dd>
              @if (p.subscription; as s) {
                {{ s.startsAt | date: 'mediumDate' }} to {{ s.expiresAt | date: 'mediumDate' }}{{ s.cancelledAt ? ' · ' + (s.cancelReason ?? 'ended') : '' }}
              } @else {
                —
              }
            </dd>
          </div>
        </dl>

        @if (refundable()) {
          <section class="card">
            <h2>Refund</h2>
            <p class="hint">
              Up to ₹{{ remaining() }} can still be refunded. Leave the amount empty to refund the
              full remainder. Store purchases are refunded in the store console and recorded here.
            </p>
            @if (error()) {
              <div class="notice error" role="alert">{{ error() }}</div>
            }
            @if (!confirming()) {
              <form class="refund-form" (ngSubmit)="review()">
                <label>Amount (INR, optional)
                  <input name="amount" type="number" min="1" [max]="remaining()" step="1" [(ngModel)]="amount" />
                </label>
                <label>Reason
                  <input name="reason" minlength="3" maxlength="200" required [(ngModel)]="reason" />
                </label>
                <button type="submit" class="primary">Review refund</button>
              </form>
            } @else {
              <div class="confirm" role="alertdialog" aria-labelledby="refund-confirm-title">
                <b id="refund-confirm-title">Confirm refund of ₹{{ refundAmount() }}?</b>
                <p>This cannot be undone. Reason: {{ reason.trim() }}</p>
                <button class="primary" (click)="submit()" [disabled]="saving()">
                  {{ saving() ? 'Refunding…' : 'Confirm refund' }}
                </button>
                <button (click)="confirming.set(false)" [disabled]="saving()">Back</button>
              </div>
            }
          </section>
        }

        <section class="card">
          <h2>Status history</h2>
          <table><thead><tr><th>Status</th><th>When</th><th>Reason</th></tr></thead><tbody>
            @for (s of p.statusHistory; track $index) {
              <tr><td>{{ label(s.status) }}</td><td>{{ s.at | date: 'medium' }}</td><td>{{ s.reason ?? '—' }}</td></tr>
            }
          </tbody></table>
        </section>

        <section class="card">
          <h2>Refunds</h2>
          @if (p.refunds.length === 0) {
            <p class="hint">No refunds.</p>
          } @else {
            <table><thead><tr><th>Amount</th><th>Status</th><th>Reason</th><th>Requested</th></tr></thead><tbody>
              @for (r of p.refunds; track r.id) {
                <tr><td>₹{{ r.amountInr }}</td><td>{{ label(r.status) }}</td><td>{{ r.reason ?? '—' }}</td><td>{{ r.requestedAt | date: 'medium' }}</td></tr>
              }
            </tbody></table>
          }
        </section>

        <section class="card">
          <h2>Provider events</h2>
          @if (p.events.length === 0) {
            <p class="hint">No provider events recorded.</p>
          } @else {
            <table><thead><tr><th>Provider</th><th>Event</th><th>Outcome</th><th>Received</th></tr></thead><tbody>
              @for (e of p.events; track $index) {
                <tr><td>{{ label(e.provider) }}</td><td>{{ e.type }}</td><td>{{ e.outcome }}</td><td>{{ e.receivedAt | date: 'medium' }}</td></tr>
              }
            </tbody></table>
          }
        </section>

        <section class="card">
          <h2>Audit trail</h2>
          @if (p.audit.length === 0) {
            <p class="hint">No audit entries.</p>
          } @else {
            <table><thead><tr><th>Actor</th><th>Action</th><th>When</th></tr></thead><tbody>
              @for (a of p.audit; track $index) {
                <tr><td>{{ a.actor }}</td><td>{{ a.action }}</td><td>{{ a.at | date: 'medium' }}</td></tr>
              }
            </tbody></table>
          }
        </section>
      }
    </section>
  `,
  styles: [
    `
      .detail { display: grid; gap: 16px; padding: 24px; max-width: 980px; }
      .back { color: #245fc9; font-size: 12px; text-decoration: none; }
      .head { display: flex; justify-content: space-between; align-items: flex-start; }
      .eyebrow { color: #8490a0; font-size: 10px; font-weight: 700; letter-spacing: 0.08em; }
      h1 { margin: 4px 0; font-size: 22px; }
      h2 { margin: 0 0 10px; font-size: 14px; }
      .ref { margin: 0; color: #718094; font-size: 11px; font-family: monospace; }
      .badge { padding: 4px 10px; border-radius: 20px; background: #f1f3f6; color: #48576a; font-size: 11px; font-weight: 700; }
      .facts { display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 12px; margin: 0; }
      .facts dt { color: #8490a0; font-size: 10px; font-weight: 700; }
      .facts dd { margin: 2px 0 0; font-size: 12px; word-break: break-all; }
      .card { padding: 16px; border: 1px solid #e4e9ef; border-radius: 10px; background: #fff; }
      table { width: 100%; border-collapse: collapse; font-size: 11px; text-align: left; }
      th, td { padding: 7px 8px; border-top: 1px solid #f0f2f5; }
      .hint { margin: 0 0 10px; color: #718094; font-size: 11px; }
      .notice { padding: 10px 12px; border-radius: 8px; font-size: 12px; }
      .notice.error { background: #fff0ef; color: #b4514d; }
      .notice.ok { background: #eaf7f0; color: #23825b; }
      .refund-form { display: flex; gap: 12px; align-items: flex-end; flex-wrap: wrap; }
      .refund-form label { display: grid; gap: 4px; font-size: 11px; }
      input { padding: 7px 9px; border: 1px solid #d1d5db; border-radius: 6px; font: inherit; }
      button { padding: 7px 12px; border: 1px solid #d1d5db; border-radius: 6px; background: #fff; cursor: pointer; }
      button.primary { border-color: #245fc9; background: #245fc9; color: #fff; }
      button:disabled { opacity: 0.5; cursor: not-allowed; }
      .confirm { display: grid; gap: 8px; justify-items: start; padding: 12px; border: 1px solid #f0d9a6; border-radius: 8px; background: #fff9ec; }
      .confirm p { margin: 0; font-size: 12px; }
    `,
  ],
})
export class PaymentDetailPage {
  private readonly api = inject(AdminApi);
  private readonly auth = inject(AuthService);
  private readonly route = inject(ActivatedRoute);

  readonly payment = signal<PaymentDetail | null>(null);
  readonly loading = signal(true);
  readonly loadError = signal('');
  readonly error = signal('');
  readonly notice = signal('');
  readonly saving = signal(false);
  readonly confirming = signal(false);
  amount: number | null = null;
  reason = '';

  readonly remaining = computed(() => {
    const p = this.payment();
    return p ? Math.max(0, p.amountInr - p.refundedAmountInr) : 0;
  });
  readonly refundable = computed(() => {
    const p = this.payment();
    const user = this.auth.user();
    const allowed = user?.role === 'super_admin' || !!user?.permissions.includes('payments.refund');
    return !!p && allowed && ['paid', 'partially_refunded'].includes(p.status) && this.remaining() > 0;
  });

  constructor() {
    this.load();
  }

  label(value: string): string {
    return value.replaceAll('_', ' ');
  }

  refundAmount(): number {
    return this.amount ? Number(this.amount) : this.remaining();
  }

  load(): void {
    const ref = this.route.snapshot.paramMap.get('ref') ?? '';
    this.loading.set(true);
    this.loadError.set('');
    this.api.paymentDetail(ref).subscribe({
      next: (p) => {
        this.payment.set(p);
        this.loading.set(false);
      },
      error: (error: unknown) => {
        this.payment.set(null);
        this.loadError.set(
          error instanceof HttpErrorResponse && error.status === 404
            ? 'This payment was not found.'
            : 'The payment could not be loaded. Check your access and try again.',
        );
        this.loading.set(false);
      },
    });
  }

  review(): void {
    this.error.set('');
    const amount = this.amount === null || (this.amount as unknown) === '' ? null : Number(this.amount);
    if (amount !== null && (!Number.isInteger(amount) || amount < 1 || amount > this.remaining())) {
      this.error.set(`Enter a whole-rupee amount between 1 and ${this.remaining()}.`);
      return;
    }
    if (this.reason.trim().length < 3 || this.reason.trim().length > 200) {
      this.error.set('A reason of 3 to 200 characters is required.');
      return;
    }
    this.amount = amount;
    this.confirming.set(true);
  }

  submit(): void {
    const p = this.payment();
    if (!p || this.saving() || !this.confirming()) return;
    this.saving.set(true);
    this.error.set('');
    const body: { amountInr?: number; reason: string } = { reason: this.reason.trim() };
    if (this.amount) body.amountInr = Number(this.amount);
    this.api.refundPayment(p.reference, body).subscribe({
      next: (out) => {
        this.saving.set(false);
        this.confirming.set(false);
        this.amount = null;
        this.reason = '';
        this.notice.set(
          out.manual
            ? 'Refund recorded. Complete it in the store console; the status updates once confirmed.'
            : 'Refund requested. The status updates when the provider confirms it.',
        );
        this.load();
      },
      error: () => {
        this.saving.set(false);
        this.confirming.set(false);
        this.error.set('The refund could not be started. Check the amount and your access.');
      },
    });
  }
}

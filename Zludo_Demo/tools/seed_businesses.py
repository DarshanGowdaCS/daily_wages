"""Demo businesses and a simulated payment confirmation for the isolated demo API.

No payment provider is involved: the purchase is settled by posting a signed event
to the demo API's own webhook, using a throwaway secret from .demo-credentials.
"""
import hashlib
import hmac
import json
import os
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
from seed_demo import BASE, call, sign_in  # noqa: E402


def secret():
    with open(os.path.join(os.path.dirname(__file__), ".demo-credentials")) as f:
        for line in f:
            if line.startswith("DEMO_WEBHOOK_SECRET="):
                return line.strip().split("=", 1)[1]
    raise SystemExit("DEMO_WEBHOOK_SECRET missing")


def confirm_payment(order_id, amount_inr):
    raw = json.dumps({"orderId": order_id, "status": "paid", "amountInr": amount_inr}).encode()
    signature = hmac.new(secret().encode(), raw, hashlib.sha256).hexdigest()
    req = urllib.request.Request(BASE + "/webhooks/payment", data=raw, method="POST")
    req.add_header("Content-Type", "application/json")
    req.add_header("X-Signature", signature)
    with urllib.request.urlopen(req, timeout=20) as resp:
        return resp.status


def purchase(token, plan_id):
    key = "demo-" + os.urandom(8).hex()
    return call("POST", "/subscription/purchases", {"planId": plan_id}, token, headers={"Idempotency-Key": key})


def subscribe(phone, plan_id="quarterly", amount=499):
    """Signs the business in, creates a purchase and settles it with a signed demo event."""
    token = sign_in(phone, "business", "")
    status, order = purchase(token, plan_id)
    assert status in (200, 201), (status, order)
    confirm_payment(order["orderId"], amount)
    return token


if __name__ == "__main__":
    for name, phone, plan, amount, pay in [
        ("Sri Lakshmi Constructions", "+916000000201", "quarterly", 499, True),
        ("Metro Interiors", "+916000000202", "monthly", 199, True),
        ("Greenfield Hardware", "+916000000203", None, 0, False),
    ]:
        token = sign_in(phone, "business", name)
        if pay:
            status, order = purchase(token, plan)
            assert status in (200, 201), (status, order)
            confirm_payment(order["orderId"], amount)
        print(name, "ok", "subscribed" if pay else "not subscribed")

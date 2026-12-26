import hmac, hashlib, json, subprocess, sys, urllib.request

SECRET = b"demo-only-secret"
out = subprocess.run(
    "cd /Users/tkm09082/Learning_buddy/Own_app && docker compose exec -T api node -e '"
    "const {MongoClient}=require(\"mongodb\");(async()=>{const c=await MongoClient.connect(process.env.MONGODB_URI);"
    "const p=await c.db(\"zludo\").collection(\"purchases\").find({status:\"pending\"}).sort({created_at:-1}).limit(1).toArray();"
    "console.log(JSON.stringify(p[0]));await c.close()})()'",
    shell=True, capture_output=True, text=True).stdout
p = json.loads(out.strip().splitlines()[-1])
raw = json.dumps({"orderId": p["_id"], "status": "paid", "amountInr": p["amount_inr"]}).encode()
sig = hmac.new(SECRET, raw, hashlib.sha256).hexdigest()
req = urllib.request.Request("http://127.0.0.1:8080/webhooks/payment", data=raw,
                             headers={"x-signature": sig, "Content-Type": "application/json"}, method="POST")
print(p["_id"], p["amount_inr"], urllib.request.urlopen(req).status)

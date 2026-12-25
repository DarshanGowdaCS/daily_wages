"""Seeds the isolated demo API (127.0.0.1:8082) with dummy workers through its public API.

Everything is fictional: names, +91 6000000NNN placeholder numbers and
generated initial-letter avatars. Sign-in codes come from the demo API's console log.
"""
import io
import json
import re
import subprocess
import time
import urllib.error
import urllib.request

from PIL import Image, ImageDraw, ImageFont

BASE = "http://127.0.0.1:8082"
CONTAINER = "own_app-demo-api-1"
CENTRE = (12.9716, 77.5946)

# name, phone, skills, lat, lng, available, allowContact, avatar colour
WORKERS = [
    ("Ravi Kumar", "+916000000011", ["electrician", "helper"], 12.9750, 77.5950, True, True, "#1565C0"),
    ("Suresh Gowda", "+916000000012", ["plumber"], 12.9850, 77.6050, True, True, "#2E7D32"),
    ("Anil Shetty", "+916000000013", ["painter"], 12.9300, 77.5500, True, True, "#C62828"),
    ("Manjunath Rao", "+916000000014", ["electrician", "plumber"], 13.0200, 77.6400, True, False, "#6A1B9A"),
    ("Lakshmi Devi", "+916000000015", ["cleaning", "helper"], 12.9600, 77.6100, True, True, "#EF6C00"),
    ("Imran Pasha", "+916000000016", ["carpenter"], 12.9500, 77.5700, True, True, "#00838F"),
    ("Venkatesh Murthy", "+916000000017", ["mason", "helper"], 12.9900, 77.5500, False, True, "#4E342E"),
    ("Geetha Nair", "+916000000018", ["cleaning"], 12.9400, 77.6200, True, True, "#AD1457"),
    ("Prakash Hegde", "+916000000019", ["driver"], 13.0000, 77.5800, True, True, "#37474F"),
    ("Savitha Reddy", "+916000000020", ["gardener", "mechanic"], 12.9800, 77.5700, True, True, "#558B2F"),
]


def call(method, path, body=None, token=None, raw=None, ctype="application/json", headers=None):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    req = urllib.request.Request(BASE + path, data=data, method=method)
    for key, value in (headers or {}).items():
        req.add_header(key, value)
    if data is not None:
        req.add_header("Content-Type", ctype)
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            text = resp.read().decode()
            return resp.status, json.loads(text) if text else None
    except urllib.error.HTTPError as err:
        text = err.read().decode()
        return err.code, json.loads(text) if text else None


def latest_code(phone):
    out = subprocess.run(["docker", "logs", CONTAINER], capture_output=True, text=True).stdout
    codes = re.findall(re.escape(phone) + r": (\d+)", out)
    return codes[-1]


def sign_in(phone, role, name):
    status, challenge = call("POST", "/auth/otp/request", {"phone": phone, "role": role})
    for _ in range(12):
        if status != 429:
            break
        time.sleep(10)
        status, challenge = call("POST", "/auth/otp/request", {"phone": phone, "role": role})
    assert status in (200, 201), (status, challenge)
    code = latest_code(phone)
    status, session = call("POST", "/auth/otp/verify", {"challengeId": challenge["challengeId"], "code": code, "name": name, "language": "en"})
    assert status == 200, (status, session)
    return session["accessToken"]


def avatar(name, colour):
    size = 512
    img = Image.new("RGB", (size, size), colour)
    draw = ImageDraw.Draw(img)
    initials = "".join(p[0] for p in name.split()[:2]).upper()
    font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 220)
    box = draw.textbbox((0, 0), initials, font=font)
    draw.text(((size - box[2] - box[0]) / 2, (size - box[3] - box[1]) / 2), initials, fill="white", font=font)
    buf = io.BytesIO()
    img.save(buf, "JPEG", quality=88)
    return buf.getvalue()


def main():
    for name, phone, skills, lat, lng, available, allow, colour in WORKERS:
        token = sign_in(phone, "worker", name)
        call("PUT", "/workers/me/skills", {"skillIds": skills}, token)
        call("PUT", "/workers/me/profile", {"latitude": lat, "longitude": lng, "allowContact": allow}, token)
        call("POST", "/workers/me/availability", {"available": available}, token)
        status, _ = call("PUT", "/me/photo", token=token, raw=avatar(name, colour), ctype="image/jpeg")
        print(name, "ok", "photo", status)


if __name__ == "__main__":
    main()

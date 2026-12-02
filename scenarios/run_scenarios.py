"""
End-to-end scenarios against a running backend (default http://localhost:8090), the way the apps use it.

    python scenarios/run_scenarios.py [base-url]

Every run uses fresh, unique users, so it can run again on the same database. Prints PASS/FAIL per check and a
summary; exits 1 if anything failed. Needs the seeded admin (admin@local.test / admin12345, see README).
"""
import json, sys, time, uuid, traceback, urllib.request, urllib.error, urllib.parse

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8090").rstrip("/") + "/api/v1"
RUN = uuid.uuid4().hex[:6]
ADMIN = ("admin@local.test", "admin12345")
PNG = bytes.fromhex("89504E470D0A1A0A0000000D4948445200000001000000010806000000"
                    "1F15C4890000000D4944415478DA63F8FFFF3F0005FE02FE0DEFA62F0000000049454E44AE426082")

results = []          # (scenario, check, ok, detail)
current = ["-"]


class Resp:
    def __init__(self, status, body):
        self.status, self.raw = status, body
        try: self.json = json.loads(body) if body else None
        except ValueError: self.json = None
    @property
    def code(self): return (self.json or {}).get("code") if isinstance(self.json, dict) else None
    def __getitem__(self, k): return self.json[k]


def call(method, path, token=None, body=None, raw=None, ctype="application/json"):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Client", "mobile")                      # refresh token in the body, like the phone app
    if data is not None: req.add_header("Content-Type", ctype)
    if token: req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=30) as r: return Resp(r.status, r.read().decode())
    except urllib.error.HTTPError as e: return Resp(e.code, e.read().decode())


get = lambda p, t=None: call("GET", p, t)
post = lambda p, t=None, b=None: call("POST", p, t, b if b is not None else {})
put = lambda p, t=None, b=None: call("PUT", p, t, b)


def upload(token, purpose="PROOF"):
    boundary = "----x" + uuid.uuid4().hex
    body = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"shot.png\"\r\n"
            f"Content-Type: image/png\r\n\r\n").encode() + PNG + f"\r\n--{boundary}--\r\n".encode()
    r = call("POST", f"/files?purpose={purpose}", token, raw=body, ctype="multipart/form-data; boundary=" + boundary)
    assert r.status == 201, f"upload {r.status} {r.raw[:200]}"
    return r["id"]


def check(name, ok, detail=""):
    results.append((current[0], name, bool(ok), "" if ok else str(detail)[:300]))
    print(("  PASS  " if ok else "  FAIL  ") + name + ("" if ok else f"   -> {str(detail)[:300]}"))
    return ok


def expect(name, r, status, code=None):
    ok = r.status == status and (code is None or r.code == code)
    return check(name, ok, f"got {r.status} {r.raw[:200]}")


def dev_mails(to):
    """Emails the dev server would have sent to that address, newest first (GET /dev-mail; dev server only)."""
    with urllib.request.urlopen(BASE.replace("/api/v1", "") + "/dev-mail?to=" + urllib.parse.quote(to), timeout=10) as r:
        return json.loads(r.read().decode())


def dev_mail_token(to, subject):
    """The token from the link in the newest email with that subject."""
    import re
    for m in dev_mails(to):
        if m["subject"] == subject:
            return re.search(r"token=([A-Za-z0-9_-]+)", m["text"]).group(1)
    return None


def notifs(token): return get("/notifications", token).json or []
def has_notif(token, type_, text=None):
    return any(n["type"] == type_ and (text is None or text in n["payloadJson"]) for n in notifs(token))


def login(email, pw="password123"):
    r = post("/auth/login", None, {"email": email, "password": pw})
    assert r.status == 200, f"login {email}: {r.status} {r.raw[:200]}"
    return r["accessToken"]


def register(name, role, both=False):
    email = f"{name.lower().replace(' ', '.')}.{RUN}@scenario.test"
    r = post("/auth/register", None, {"email": email, "password": "password123", "role": role, "fullName": name,
                                      "linkedinUrl": f"linkedin.com/in/{name.lower().replace(' ', '-')}-{RUN}",
                                      **({"bothRoles": True} if both else {})})
    assert r.status == 201, f"register {email}: {r.status} {r.raw[:200]}"
    return {"email": email, "token": r["accessToken"], "id": r["user"]["id"], "name": name}


def approve(admin, user):
    expect(f"admin approves {user['name']}", post(f"/admin/users/{user['id']}/approve", admin), 200)


def verified_referrer(admin, name, company, payout="PLATFORM", extra=None):
    u = register(name, "REFERRER")
    post("/referrer/verification", u["token"], {"companyName": company, "roleTitle": "Engineer"})
    for v in get("/admin/verifications", admin).json:
        if v["email"] == u["email"]: post(f"/admin/verifications/{v['id']}/approve", admin)
    body = {"displayMode": "PUBLIC", "payoutMode": payout, **(extra or {})}
    r = put("/referrer/profile", u["token"], body)
    assert r.status == 200, f"profile {r.status} {r.raw[:200]}"
    return u


def scenario(title):
    def wrap(fn):
        def run(*a):
            current[0] = title
            print(f"\n=== {title}")
            try: fn(*a)
            except Exception as e:
                check("scenario ran to the end", False, f"{type(e).__name__}: {e}")
                traceback.print_exc(limit=1)
        run.__name__ = fn.__name__
        return run
    return wrap


# ------------------------------------------------------------------------------------------------ scenarios

@scenario("1. Sign up, admin review, reject with reason, ask again, approve")
def s1(admin, ctx):
    post("/notifications/read-all", admin)
    c = register("Hana Fouad", "CANDIDATE")
    check("new account starts PENDING", get("/me", c["token"])["approvalStatus"] == "PENDING")
    check("admin is notified about the account to review", has_notif(admin, "ADMIN_ACCOUNT_TO_REVIEW", "Hana Fouad"))
    expect("reject needs a note for OTHER", post(f"/admin/users/{c['id']}/reject", admin, {"reason": "OTHER"}), 400, "NOTE_REQUIRED")
    expect("admin rejects: name doesn't match LinkedIn",
           post(f"/admin/users/{c['id']}/reject", admin, {"reason": "NAME_MISMATCH", "note": "LinkedIn says Hana F. Ali"}), 200)
    me = get("/me", c["token"])
    check("user sees REJECTED with reason and note", me["approvalStatus"] == "REJECTED" and me["approvalReason"] == "NAME_MISMATCH"
          and "Hana F. Ali" in (me["approvalNote"] or ""), me.raw)
    check("user is notified of the rejection", has_notif(c["token"], "ACCOUNT_REJECTED"))
    put("/candidate/profile", c["token"], {"fullName": "Hana F. Ali"})
    expect("user asks for review again", post("/me/review-again", c["token"]), 200)
    check("admin is told the user asked again", has_notif(admin, "ADMIN_ACCOUNT_TO_REVIEW", '"again":true'))
    approve(admin, c)
    check("approved user is told they can start searching", has_notif(c["token"], "ACCOUNT_APPROVED", "CANDIDATE"))


@scenario("2. Referrer onboarding: company search ignores case, LinkedIn check, nickname, InstaPay name")
def s2(admin, ctx):
    base = verified_referrer(admin, "Nour Base", f"Nokia{RUN}")          # someone already added the company
    found = get(f"/companies?q=nokia{RUN}".lower()).json
    check("search 'nokia' in lower case finds 'Nokia'", len(found) == 1 and found[0]["name"] == f"Nokia{RUN}", found)
    company_id = found[0]["id"]
    r = register("Tarek Saleh", "REFERRER")
    v = post("/referrer/verification", r["token"], {"companyName": f"  NOKIA{RUN}  ", "roleTitle": "Backend Engineer"})
    check("typing the company in another case uses the same company", v.status == 201 and v["companyName"] == f"Nokia{RUN}", v.raw)
    check("admin is notified about the LinkedIn check", has_notif(admin, "ADMIN_VERIFICATION_TO_REVIEW", "Tarek Saleh"))
    q = [x for x in get("/admin/verifications", admin).json if x["email"] == r["email"]]
    check("verification is in the admin queue, not flagged as a new company", q and not q[0].get("newCompany"), q)
    expect("admin approves the LinkedIn check", post(f"/admin/verifications/{q[0]['id']}/approve", admin), 200)
    check("approving the LinkedIn check approves the account", get("/me", r["token"])["approvalStatus"] == "APPROVED")
    check("referrer is told they're verified", has_notif(r["token"], "VERIFICATION_APPROVED"))
    expect("anonymous needs a nickname", put("/referrer/profile", r["token"], {"displayMode": "ANONYMOUS", "payoutMode": "PLATFORM"}), 400, "NICKNAME_REQUIRED")
    nick = f"Quiet Fox {RUN}"
    expect("anonymous with a unique nickname", put("/referrer/profile", r["token"], {"displayMode": "ANONYMOUS", "payoutMode": "PLATFORM", "nickname": nick}), 200)
    expect("same nickname in another case is taken", put("/referrer/profile", base["token"], {"nickname": nick.upper()}), 409, "NICKNAME_TAKEN")
    expect("direct payout without an InstaPay number", put("/referrer/profile", r["token"], {"payoutMode": "DIRECT"}), 400, "INSTAPAY_REQUIRED")
    expect("InstaPay name in the wrong format", put("/referrer/profile", r["token"],
           {"payoutMode": "DIRECT", "instapayNumber": "01011112222", "instapayName": "Tarek Saleh"}), 400, "INVALID_INSTAPAY_NAME")
    p = put("/referrer/profile", r["token"], {"payoutMode": "DIRECT", "instapayNumber": "01011112222", "instapayName": "tarek s****"})
    check("InstaPay name saved in InstaPay's format", p.status == 200 and p["instapayName"] == "TAREK S****", p.raw)
    ctx.update(nokia=company_id, tarek=r, nour=base, nick=nick)


@scenario("3. New company: added by a referrer, waits, admin renames and approves")
def s3(admin, ctx):
    r = register("Mai Hassan", "REFERRER")
    name = f"acme robotics {RUN}"
    post("/referrer/verification", r["token"], {"companyName": name, "roleTitle": "QA"})
    s = get(f"/companies?q=ACME ROBOTICS {RUN}".replace(" ", "%20")).json
    check("new company is found by search, marked not approved", len(s) == 1 and s[0]["approved"] is False, s)
    check("new company is hidden from the public company list", name not in get("/companies").raw.lower())
    check("the verification queue flags it as a new company",
          any(v["email"] == r["email"] and v.get("newCompany") for v in get("/admin/verifications", admin).json))
    cid = s[0]["id"]
    expect("admin can't rename it to an existing company (any case)", put(f"/admin/companies/{cid}", admin, {"name": f"NOKIA{RUN}"}), 409, "COMPANY_EXISTS")
    expect("admin fixes the capitals", put(f"/admin/companies/{cid}", admin, {"name": f"Acme Robotics {RUN}"}), 200)
    expect("admin approves it", post(f"/admin/companies/{cid}/approve", admin), 200)
    check("approved company appears in the public list", f"Acme Robotics {RUN}" in get("/companies").raw)
    check("the referrer's request shows the fixed name", get("/referrer/verification", r["token"])["companyName"] == f"Acme Robotics {RUN}")


@scenario("4. Posting an opportunity: duplicates, colleagues and job alerts")
def s4(admin, ctx):
    nour, tarek, nokia = ctx["nour"], ctx["tarek"], ctx["nokia"]
    fans = {}
    for key, alert in {"kube": {"keyword": "Kubernetes"}, "java": {"keyword": "Java"}, "company": {"companyId": nokia},
                       "dataAtNokia": {"field": "data-and-ai", "companyId": nokia}, "devops": {"specialization": "devops-and-cloud"}}.items():
        c = register(f"Fan {key}", "CANDIDATE"); approve(admin, c)
        expect(f"job alert saved ({key})", put("/candidate/interests", c["token"], {"interests": [alert]}), 200)
        fans[key] = c
    expect("an alert needs a role, company or technology", put("/candidate/interests", fans["java"]["token"], {"interests": [{"seniority": "SENIOR"}]}), 400, "INTEREST_EMPTY")
    link = f"https://nokia.test/jobs/{RUN}"
    o = post("/opportunities", nour["token"], {"title": "Cloud Platform Engineer", "specialization": "devops-and-cloud", "jobLink": link,
                                              "description": "Run our Kubernetes clusters; JavaScript is a plus.", "capacity": 3, "price": 300})
    expect("referrer posts an opportunity", o, 201)
    dup = post("/opportunities", tarek["token"], {"title": "Cloud Platform Engineer", "specialization": "devops-and-cloud", "jobLink": link, "capacity": 2, "price": 250})
    check("the same job posted again by a colleague is not duplicated", dup.status in (409, 200, 201) and
          (dup.status == 409 or dup.json.get("id") == o["id"]), f"{dup.status} {dup.raw[:200]}")
    time.sleep(0.5)
    check("colleague at the same company is told (to offer a referral)", has_notif(tarek["token"], "NEW_OPPORTUNITY_IN_COMPANY"))
    check("poster is not notified about their own post", not has_notif(nour["token"], "NEW_OPPORTUNITY_IN_COMPANY"))
    check("alert 'Kubernetes' matches", has_notif(fans["kube"]["token"], "NEW_OPPORTUNITY_MATCH"))
    check("alert 'Java' does not match 'JavaScript'", not has_notif(fans["java"]["token"], "NEW_OPPORTUNITY_MATCH"))
    check("alert 'company Nokia' matches", has_notif(fans["company"]["token"], "NEW_OPPORTUNITY_MATCH"))
    check("alert 'Data at Nokia' does not match a DevOps job", not has_notif(fans["dataAtNokia"]["token"], "NEW_OPPORTUNITY_MATCH"))
    check("alert 'DevOps' matches", has_notif(fans["devops"]["token"], "NEW_OPPORTUNITY_MATCH"))
    j = post(f"/opportunities/{o['id']}/offers", tarek["token"], {"price": 200, "capacity": 2})
    check("colleague joins the opportunity with their own price", j.status in (200, 201), j.raw[:200])
    cards = get(f"/opportunities/{o['id']}/offers").json
    check("two referrers offer on the opportunity", len(cards) == 2, cards)
    anon = [c for c in cards if c["referrer"]["displayName"] == ctx["nick"]]
    check("anonymous referrer shows the nickname, not the real name", anon and "Tarek" not in json.dumps(anon), cards)
    ctx.update(opp=o["id"], offer_nour=[c for c in cards if c["referrer"]["displayName"] != ctx["nick"]][0]["offerId"],
               offer_tarek=anon[0]["offerId"] if anon else None)


@scenario("5. Job seeker: CV links, request with a message, one active request per job")
def s5(admin, ctx):
    c = register("Omar Khaled", "CANDIDATE")
    expect("CV link must be a full https link", post("/candidate/cvs", c["token"], {"label": "Backend", "url": "drive.google.com/x"}), 400)
    cv1 = post("/candidate/cvs", c["token"], {"label": "Backend", "url": "https://drive.google.com/file/d/omar-backend/view"})
    cv2 = post("/candidate/cvs", c["token"], {"label": "DevOps", "url": "https://drive.google.com/file/d/omar-devops/view"})
    check("two CV links saved", cv1.status == 201 and cv2.status == 201, cv2.raw[:200])
    expect("not approved yet: can't ask for a referral", post("/requests", c["token"], {"offerId": ctx["offer_tarek"]}), 403, "ACCOUNT_NOT_APPROVED")
    approve(admin, c)
    points = get("/candidate/points", c["token"]).json
    r = post("/requests", c["token"], {"offerId": ctx["offer_tarek"], "cvId": cv2["id"], "message": "Solved 300 LeetCode problems"})
    expect("request sent with the DevOps CV and a message", r, 201)
    check("a point is charged", get("/candidate/points", c["token"]).json["balance"] == points["balance"] - 1,
          f"{points} -> {get('/candidate/points', c['token']).raw}")
    expect("a second request for the same job is blocked", post("/requests", c["token"], {"offerId": ctx["offer_nour"]}), 409, "ACTIVE_REQUEST_EXISTS")
    t = ctx["tarek"]
    check("referrer is notified of the new request", has_notif(t["token"], "NEW_REQUEST"))
    seen = get(f"/requests/{r['id']}", t["token"])
    check("referrer sees the chosen CV link and the message",
          "omar-devops" in seen.raw and "300 LeetCode" in seen.raw and "omar-backend" not in seen.raw, seen.raw[:300])
    check("job seeker can't see the referrer's InstaPay before payment", "01011112222" not in get(f"/requests/{r['id']}", c["token"]).raw)
    ctx.update(omar=c, req=r["id"])


@scenario("6. Chat: contact details are hidden, both sides talk")
def s6(admin, ctx):
    c, t, req = ctx["omar"], ctx["tarek"], ctx["req"]
    post(f"/requests/{req}/open", t["token"])
    m = post(f"/requests/{req}/chat", t["token"], {"body": "Apply on the company site first. Call me 01012345678 or mail me x@y.com"})
    check("phone number and email are hidden in chat", m.status == 201 and "01012345678" not in m.raw and "x@y.com" not in m.raw, m.raw[:200])
    expect("job seeker replies", post(f"/requests/{req}/chat", c["token"], {"body": "Done, applied!"}), 201)
    check("job seeker gets a chat notification", has_notif(c["token"], "NEW_CHAT_MESSAGE"))
    check("chat list shows unread for the referrer", get("/chats/unread-count", t["token"]).json["count"] >= 1)


@scenario("7. Referral to payment (direct InstaPay): referred, interview, pay, confirm, commission")
def s7(admin, ctx):
    c, t, req = ctx["omar"], ctx["tarek"], ctx["req"]
    expect("referrer accepts", post(f"/requests/{req}/accept", t["token"]), 200)
    expect("referrer marks referred with a screenshot", post(f"/requests/{req}/referred", t["token"], {"proofFileId": upload(t["token"])}), 200)
    expect("job seeker confirms the interview", post(f"/requests/{req}/interview", c["token"]), 200)
    pay = get(f"/requests/{req}/payment", c["token"])
    ins = (pay.json or {}).get("instructions") or {}
    check("payment is due with the referrer's InstaPay number and name",
          pay.json and pay["status"] == "DUE" and ins.get("payTo") == "01011112222" and ins.get("payToName") == "TAREK S****", pay.raw[:300])
    check("job seeker doesn't see the platform's cut", "commission" not in pay.raw.lower())
    expect("paying needs a screenshot", post(f"/requests/{req}/payment/mark-paid", c["token"], {}), 400)
    expect("job seeker marks paid with a screenshot", post(f"/requests/{req}/payment/mark-paid", c["token"], {"fileId": upload(c["token"])}), 200)
    check("referrer is told the money was sent", has_notif(t["token"], "PAYMENT_MARKED_PAID"))
    expect("referrer confirms receipt", post(f"/requests/{req}/payment/confirm", t["token"]), 200)
    com = [x for x in get("/referrer/commissions", t["token"]).json if x["requestId"] == req]
    check("a commission is due to the platform (20% of 200 = 40)", com and float(com[0]["amount"]) == 40.0, com)
    post("/notifications/read-all", admin)
    expect("referrer uploads the commission transfer", post(f"/referrer/commissions/{com[0]['id']}/proof", t["token"], {"fileId": upload(t["token"])}), 200)
    check("admin is told to confirm the commission", has_notif(admin, "ADMIN_COMMISSION_TO_CONFIRM"))
    expect("admin confirms the commission", post(f"/admin/commissions/{com[0]['id']}/confirm", admin), 200)
    expect("job seeker rates the referrer", post(f"/requests/{req}/rating", c["token"], {"stars": 5, "comment": "Fast and honest"}), 201)


@scenario("8. Via platform: rejection with feedback, then pay the platform, admin confirms and pays out")
def s8(admin, ctx):
    nour = ctx["nour"]
    a = register("Laila Samy", "CANDIDATE"); approve(admin, a)
    post("/candidate/cvs", a["token"], {"label": "CV", "url": "https://drive.google.com/file/d/laila/view"})
    r = post("/requests", a["token"], {"offerId": ctx["offer_nour"]})
    expect("request to the platform-mode referrer", r, 201)
    expect("rejecting with 'needs improvement' needs feedback", post(f"/requests/{r['id']}/reject", nour["token"], {"reason": "CV_NEEDS_IMPROVEMENT"}), 400)
    expect("referrer rejects with feedback", post(f"/requests/{r['id']}/reject", nour["token"],
           {"reason": "CV_NEEDS_IMPROVEMENT", "feedback": "Add your Kubernetes projects"}), 200)
    seen = get(f"/requests/{r['id']}", a["token"]).raw + get(f"/requests/{r['id']}/history", a["token"]).raw
    check("job seeker sees the reason and the feedback", "CV_NEEDS_IMPROVEMENT" in seen and "Add your Kubernetes projects" in seen, seen[:300])
    check("job seeker is notified", has_notif(a["token"], "REQUEST_STATUS_CHANGED"))
    b = register("Karim Adel", "CANDIDATE"); approve(admin, b)
    post("/candidate/cvs", b["token"], {"label": "CV", "url": "https://drive.google.com/file/d/karim/view"})
    r2 = post("/requests", b["token"], {"offerId": ctx["offer_nour"]})
    for step, path, who in [("accept", "accept", nour), ("referred", "referred", nour), ("interview", "interview", b)]:
        expect(f"{step}", post(f"/requests/{r2['id']}/{path}", who["token"]), 200)
    post("/notifications/read-all", admin)
    pay = get(f"/requests/{r2['id']}/payment", b["token"])
    expect("job seeker pays the platform", post(f"/requests/{r2['id']}/payment/mark-paid", b["token"], {"fileId": upload(b["token"])}), 200)
    check("admin is told to confirm the payment", has_notif(admin, "ADMIN_PAYMENT_TO_CONFIRM"))
    expect("admin confirms", post(f"/admin/payments/{pay['id']}/confirm", admin), 200)
    po = post(f"/admin/payments/{pay['id']}/payout", admin, {"reference": f"IPN-{RUN}"})
    check("admin pays the referrer out (300 - 25% = 225)", po.status == 200 and float(po["referrerNet"]) == 225.0, po.raw[:200])
    check("referrer is told the payout was sent", has_notif(nour["token"], "PAYOUT_SENT"))
    check("request is completed", get(f"/requests/{r2['id']}", b["token"])["status"] == "COMPLETED")


@scenario("9. Reports, block and unblock")
def s9(admin, ctx):
    nour = ctx["nour"]
    d = register("Rami Nabil", "CANDIDATE"); approve(admin, d)
    post("/candidate/cvs", d["token"], {"label": "CV", "url": "https://drive.google.com/file/d/rami/view"})
    r = post("/requests", d["token"], {"offerId": ctx["offer_nour"]})
    expect("can't report before the request is accepted", post(f"/requests/{r['id']}/reports", nour["token"], {"reason": "ABUSE", "description": "x"}), 409, "REPORT_NOT_APPLICABLE")
    post(f"/requests/{r['id']}/accept", nour["token"])
    post("/notifications/read-all", admin)
    rep = post(f"/requests/{r['id']}/reports", nour["token"], {"reason": "ABUSE", "description": "Insulting messages"})
    expect("referrer reports the job seeker", rep, 201)
    check("admin is told about the report", has_notif(admin, "ADMIN_NEW_REPORT"))
    check("the reported person is told a report was opened", has_notif(d["token"], "REPORT_OPENED"))
    case = get(f"/admin/reports/{rep['id']}", admin)
    check("admin case file has timeline and chat", case.status == 200 and "history" in case.raw.lower(), case.raw[:200])
    expect("admin blocks the user via the report", post(f"/admin/reports/{rep['id']}/resolve", admin,
           {"action": "BLOCK_REPORTED", "resolution": "Abuse confirmed"}), 200)
    expect("blocked user's token stops working", get("/me", d["token"]), 401)
    expect("blocked user can't log in", post("/auth/login", None, {"email": d["email"], "password": "password123"}), 403)
    expect("blocked email can't sign up again", post("/auth/register", None, {"email": d["email"], "password": "password123",
           "role": "CANDIDATE", "fullName": "Rami", "linkedinUrl": f"linkedin.com/in/other-{RUN}"}), 403, "BLACKLISTED")
    expect("admin unblocks", post(f"/admin/users/{d['id']}/unblock", admin), 200)
    t = login(d["email"])
    check("unblocked user can log in and is told", has_notif(t, "ACCOUNT_UNBLOCKED"))


@scenario("10. One login, both roles")
def s10(admin, ctx):
    u = register("Salma Tamer", "CANDIDATE", both=True); approve(admin, u)
    me = get("/me", u["token"]).json
    check("account holds both roles", set(me.get("roles", [])) >= {"CANDIDATE", "REFERRER"}, me)
    sw = post("/auth/switch-role", u["token"], {"role": "REFERRER"})
    check("switches to referrer without logging out", sw.status == 200 and sw["user"]["role"] == "REFERRER", sw.raw[:200])
    expect("as a referrer (not verified yet) can't post", post("/opportunities", sw["accessToken"], {"title": "x", "specialization": "devops-and-cloud",
           "jobLink": f"https://x.test/{RUN}", "capacity": 1}), 403)
    expect("admin can't switch roles", post("/auth/switch-role", admin, {"role": "CANDIDATE"}), 403)


@scenario("11. Security: access rules and sessions")
def s11(admin, ctx):
    c = ctx["omar"]
    expect("no token: private endpoints refuse", get("/me"), 401)
    expect("job seeker can't use admin endpoints (403, not a logout-causing 401)", get("/admin/users", c["token"]), 403, "FORBIDDEN")
    expect("job seeker can't read someone else's request", get(f"/requests/{ctx['req']}", register("Stranger X", "CANDIDATE")["token"]), 404)
    pub = get(f"/opportunities/{ctx['opp']}/offers").raw
    check("public offers never show emails or InstaPay numbers", all(x not in pub for x in ["@scenario.test", "01011112222"]), pub[:300])
    anon = [o for o in get(f"/opportunities/{ctx['opp']}/offers").json if o["referrer"]["anonymous"]]
    check("an anonymous referrer's LinkedIn and real name stay hidden", anon and "linkedin" not in json.dumps(anon).lower()
          and "Tarek" not in json.dumps(anon), anon)
    l = post("/auth/login", None, {"email": c["email"], "password": "password123"})
    rt = l["refreshToken"]
    r1 = post("/auth/refresh", None, {"refreshToken": rt})
    r2 = post("/auth/refresh", None, {"refreshToken": rt})
    check("two refreshes at once from one app both work (no surprise logout)", r1.status == 200 and r2.status == 200, f"{r1.status} {r2.status}")
    expect("wrong password", post("/auth/login", None, {"email": c["email"], "password": "nope-nope"}), 401, "BAD_CREDENTIALS")


@scenario("12. Email: confirm the address, forgot / reset / change password")
def s12(admin, ctx):
    u = register("Dina Emad", "CANDIDATE")
    me = get("/me", u["token"]).json
    check("a new sign-up starts with an unconfirmed email", me["emailVerified"] is False and me["hasPassword"] is True, me)
    link = dev_mail_token(u["email"], "Confirm your email")
    check("a confirmation email with a link was sent", link is not None)
    expect("a wrong link is refused", post("/auth/email/verify", None, {"token": "wrong"}), 400, "INVALID_TOKEN")
    expect("the link confirms the email (no sign-in needed)", post("/auth/email/verify", None, {"token": link}), 204)
    check("the email now shows as confirmed", get("/me", u["token"])["emailVerified"] is True)
    expect("the same link can't be used twice", post("/auth/email/verify", None, {"token": link}), 400, "INVALID_TOKEN")

    expect("forgot password for an unknown email answers the same", post("/auth/password/forgot", None, {"email": f"ghost.{RUN}@scenario.test"}), 204)
    check("and sends nothing", dev_mail_token(f"ghost.{RUN}@scenario.test", "Reset your password") is None)
    old_refresh = post("/auth/login", None, {"email": u["email"], "password": "password123"})["refreshToken"]
    expect("forgot password (email typed in capitals)", post("/auth/password/forgot", None, {"email": u["email"].upper()}), 204)
    reset = dev_mail_token(u["email"], "Reset your password")
    check("a reset email with a link was sent", reset is not None)
    expect("a too-short new password is refused", post("/auth/password/reset", None, {"token": reset, "newPassword": "short"}), 400)
    expect("the link sets a new password", post("/auth/password/reset", None, {"token": reset, "newPassword": "new-secret-99"}), 204)
    expect("the old password no longer works", post("/auth/login", None, {"email": u["email"], "password": "password123"}), 401)
    expect("the new password works", post("/auth/login", None, {"email": u["email"], "password": "new-secret-99"}), 200)
    expect("every old session was signed out", post("/auth/refresh", None, {"refreshToken": old_refresh}), 401)
    check("the owner is emailed that the password changed", any(m["subject"] == "Your password was changed" for m in dev_mails(u["email"])))
    t = login(u["email"], "new-secret-99")
    expect("change password needs the right current one", post("/me/password", t, {"currentPassword": "nope-nope", "newPassword": "third-pass-1"}), 400, "WRONG_PASSWORD")
    expect("change password", post("/me/password", t, {"currentPassword": "new-secret-99", "newPassword": "third-pass-1"}), 204)
    expect("log in with the changed password", post("/auth/login", None, {"email": u["email"], "password": "third-pass-1"}), 200)


@scenario("13. Any profession: post, browse and filter mechanical, civil, finance and software jobs")
def s13(admin, ctx):
    tx = get("/taxonomy").json
    fields = {f["code"]: f for f in tx["fields"]}
    check("professions cover engineering, finance, HR, healthcare, not only tech",
          {"engineering", "finance-and-accounting", "human-resources", "healthcare-and-medical", "software-and-it"} <= set(fields))
    check("engineering has mechanical, civil and electrical", {"mechanical-engineering", "civil-engineering", "electrical-engineering"}
          <= {s["code"] for s in fields["engineering"]["specializations"]})
    check("industries cover more than software", {"automotive", "construction-and-real-estate", "oil-and-gas"} <= {i["code"] for i in tx["industries"]})

    eng = verified_referrer(admin, "Eng Poster", f"BuildCo{RUN}")
    fin = verified_referrer(admin, "Fin Poster", f"BankCo{RUN}")
    jobs = {}
    for key, who, body in [
        ("mech", eng, {"title": "HVAC Design Engineer", "specialization": "mechanical-engineering", "industry": "construction-and-real-estate",
                       "skills": ["AutoCAD", "HVAC", "Revit"]}),
        ("civil", eng, {"title": "Site Civil Engineer", "specialization": "civil-engineering", "skills": ["Primavera", "AutoCAD"]}),
        ("audit", fin, {"title": "External Auditor", "specialization": "audit", "industry": "banking-and-financial-services",
                        "skills": ["IFRS", "Excel"]}),
        ("backend", fin, {"title": "Payments Backend Engineer", "specialization": "backend-development", "skills": ["Java", "Kafka"]}),
    ]:
        r = post("/opportunities", who["token"], {**body, "capacity": 2, "jobLink": f"https://jobs.test/{RUN}/{key}"})
        expect(f"post a {key} job", r, 201)
        jobs[key] = r.json
    check("the civil job takes the company's industry (set by the first post)",
          (jobs["civil"].get("industry") or {}).get("code") == "construction-and-real-estate", jobs["civil"])
    check("the job shows field › specialization and skills", jobs["mech"]["field"]["name"] == "Engineering"
          and jobs["mech"]["specialization"]["name"] == "Mechanical Engineering" and "AutoCAD" in jobs["mech"]["skills"], jobs["mech"])
    expect("a job needs a profession from the list", post("/opportunities", eng["token"], {"title": "x", "specialization": "wizardry",
           "capacity": 1, "jobLink": f"https://jobs.test/{RUN}/x"}), 400, "INVALID_SPECIALIZATION")

    def ids(query):
        r = get("/opportunities?size=50&" + query)
        return {o["id"] for o in r.json["content"]} if r.status == 200 else {"status", r.status}
    mine = {j["id"] for j in jobs.values()}
    eng_co, fin_co = jobs["mech"]["companyId"], jobs["audit"]["companyId"]
    check("a mechanical engineer filters 'Mechanical Engineering'", ids(f"specialization=mechanical-engineering&companyId={eng_co}") == {jobs["mech"]["id"]})
    check("a civil engineer filters 'Civil Engineering'", ids(f"specialization=civil-engineering&companyId={eng_co}") == {jobs["civil"]["id"]})
    check("'All of Engineering' shows both", ids(f"field=engineering&companyId={eng_co}") == {jobs["mech"]["id"], jobs["civil"]["id"]})
    check("finance people find the audit job", ids(f"field=finance-and-accounting&companyId={fin_co}") == {jobs["audit"]["id"]})
    check("software engineers still find software jobs", ids(f"field=software-and-it&companyId={fin_co}") == {jobs["backend"]["id"]})
    check("filter by industry", jobs["audit"]["id"] in ids("industry=banking-and-financial-services")
          and jobs["mech"]["id"] not in ids("industry=banking-and-financial-services"))
    check("search a skill finds jobs in different fields", ids(f"q=autocad&companyId={eng_co}") == {jobs["mech"]["id"], jobs["civil"]["id"]})
    check("click a skill to filter by it", ids(f"skill=IFRS&companyId={fin_co}") == {jobs["audit"]["id"]})
    check("search the profession name", ids(f"q=civil&companyId={eng_co}") == {jobs["civil"]["id"]})
    check("filters combine (field AND industry)", ids("field=engineering&industry=banking-and-financial-services") & mine == set())
    check("skill suggestions", "AutoCAD" in [x["name"] for x in get("/skills?q=auto").json])


@scenario("14. Shared skills: any spelling, did-you-mean, job titles, review and merge, broader skills")
def s14(admin, ctx):
    names = lambda r: [x["name"] for x in (r.json or [])]
    check("'springboot' suggests Spring Boot", names(get("/skills?q=springboot"))[:1] == ["Spring Boot"])
    check("'k8s' suggests Kubernetes", names(get("/skills?q=k8s"))[:1] == ["Kubernetes"])
    check("typical skills for civil engineering", "AutoCAD" in names(get("/skills?specialization=civil-engineering")))
    c = get("/skills/check?name=Spring-Boot").json
    check("'Spring-Boot' is the existing Spring Boot", (c.get("match") or {}).get("name") == "Spring Boot", c)
    c = get("/skills/check?name=Javascrpt").json
    check("a typo suggests JavaScript, not Java", "JavaScript" in [x["name"] for x in c["didYouMean"]]
          and "Java" not in [x["name"] for x in c["didYouMean"]], c)
    c = get("/skills/check?name=Java%20Developer").json
    check("'Java Developer' is a job title; Java is suggested", c["looksLikeTitle"] and (c.get("titleHint") or {}).get("name") == "Java", c)

    ref = verified_referrer(admin, "Skill Poster", f"SkillCo{RUN}")
    new = f"Zyx Framework {RUN}"
    r = post("/opportunities", ref["token"], {"title": "Platform Engineer", "specialization": "backend-development", "capacity": 2,
                                              "jobLink": f"https://jobs.test/{RUN}/skills", "skills": ["SPRINGBOOT", "postgres", new]})
    expect("post with other spellings and one new skill", r, 201)
    check("spellings become the shared skills", {"Spring Boot", "PostgreSQL", new} == set(r.json["skills"]), r.json["skills"])
    expect("a job title is refused as a skill", post("/opportunities", ref["token"], {"title": "x", "specialization": "backend-development",
           "capacity": 1, "jobLink": f"https://jobs.test/{RUN}/t", "skills": ["Java Developer"]}), 400, "LOOKS_LIKE_TITLE")
    check("the new skill isn't suggested to others yet", new not in names(get("/skills?q=zyx")))
    check("admin is told a new skill waits", has_notif(admin, "ADMIN_SKILL_TO_REVIEW", new))
    co = r.json["companyId"]
    ids = lambda q: {o["id"] for o in get(f"/opportunities?size=50&companyId={co}&" + q).json["content"]}
    check("filter 'Spring' (broader) finds the Spring Boot job", r.json["id"] in ids("skill=Spring"))
    check("filter 'SQL' finds the PostgreSQL job", r.json["id"] in ids("skill=SQL"))
    check("search 'springboot' finds it", r.json["id"] in ids("q=springboot"))
    g = get("/skills/graph?name=spring%20boot").json
    check("Spring Boot is part of Spring Framework and related to Hibernate", [x["name"] for x in g["broader"]] == ["Spring Framework"]
          and "Hibernate" in [x["name"] for x in g["related"]], g)

    pending = get("/admin/skills?status=PENDING", admin).json
    mine = [x for x in pending if x["name"] == new]
    check("the new skill is in the review list", len(mine) == 1, pending[:3])
    target = post("/admin/skills", admin, {"name": f"Zyx {RUN}", "type": "TOOL"})
    expect("admin adds the proper skill", target, 201)
    m = post(f"/admin/skills/{mine[0]['id']}/merge", admin, {"intoId": target.json["skill"]["id"]})
    expect("admin merges the duplicate into it", m, 200)
    check("the old spelling now finds the merged skill", (get(f"/skills/check?name={new.replace(' ', '%20')}").json.get("match") or {}).get("name") == f"Zyx {RUN}")
    check("the job now shows the merged skill", f"Zyx {RUN}" in get(f"/opportunities/{r.json['id']}").json["skills"])


@scenario("15. Sign-up in two independent steps: email first, LinkedIn separately")
def s15(admin, ctx):
    email = f"twostep.{RUN}@scenario.test"
    r = post("/auth/register", None, {"email": email, "password": "password123", "role": "CANDIDATE", "fullName": "Two Step"})
    expect("sign up with an email only, no LinkedIn", r, 201)
    t = r["accessToken"]
    check("email step: not confirmed yet", r["user"]["emailVerified"] is False)
    check("LinkedIn step: not added yet", r["user"]["linkedinStatus"] == "NOT_ADDED")

    expect("a code needs a LinkedIn profile first", post("/me/linkedin/verification", t), 400, "LINKEDIN_REQUIRED")
    expect("bad link refused", put("/me/linkedin", t, {"linkedinUrl": "twitter.com/me"}), 400, "INVALID_LINKEDIN_URL")
    li = put("/me/linkedin", t, {"linkedinUrl": f"https://www.linkedin.com/in/two-step-{RUN}/"})
    check("LinkedIn added: not verified yet", li.status == 200 and li["status"] == "UNVERIFIED", li.raw[:200])
    li = post("/me/linkedin/verification", t)
    check("LinkedIn code while the email is still unconfirmed", li.status == 200 and li["status"] == "PENDING"
          and len(li["check"]["otp"]) == 6, li.raw[:200])
    queued = [v for v in get("/admin/verifications", admin).json if v["email"] == email]
    check("admin sees a LinkedIn-only check", queued and "companyName" not in queued[0], queued)
    expect("admin confirms the LinkedIn profile", post(f"/admin/verifications/{queued[0]['id']}/approve", admin), 200)
    me = get("/me", t).json
    check("LinkedIn verified, email still unconfirmed", me["linkedinStatus"] == "VERIFIED" and me["emailVerified"] is False, me)
    check("user is told LinkedIn is verified", has_notif(t, "LINKEDIN_VERIFIED"))

    tok = dev_mail_token(email, "Confirm your email")
    expect("email confirmed from the link", post("/auth/email/verify", None, {"token": tok}), 204)
    me = get("/me", t).json
    check("both steps done, each on its own", me["emailVerified"] is True and me["linkedinStatus"] == "VERIFIED", me)
    expect("a verified LinkedIn is locked", put("/me/linkedin", t, {"linkedinUrl": f"linkedin.com/in/other-{RUN}"}), 409, "LINKEDIN_LOCKED")


def main():
    print(f"Scenarios against {BASE}  (run {RUN})")
    admin = login(*ADMIN)
    ctx = {}
    for s in [s1, s2, s3, s4, s5, s6, s7, s8, s9, s10, s11, s12, s13, s14, s15]:
        s(admin, ctx)
    failed = [r for r in results if not r[2]]
    print(f"\n{len(results) - len(failed)}/{len(results)} checks passed")
    with open(__file__.replace("run_scenarios.py", "last_results.json"), "w", encoding="utf-8") as f:
        json.dump([{"scenario": s, "check": c, "ok": ok, "detail": d} for s, c, ok, d in results], f, indent=1)
    for s, c, _, d in failed: print(f"FAIL [{s}] {c}: {d}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

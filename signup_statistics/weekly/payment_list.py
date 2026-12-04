"""CX 주간보고용 신규결제 목록 payment_<시작>-<끝>.csv

    python3 payment_list.py <week_start> <snapshot> <out.csv> <signup_list.csv ...> -- <CRM-PAYMENT.csv ...>

- 원천은 CRM-PAYMENT export. 여러 개를 넘기면 합치고 (ikey, 결제일, 결제시각, 금액) 으로 중복을 지운다.
  export 마다 덮는 기간이 달라서(월초 전체 · 주간) 주 하나를 덮으려면 둘 이상이 필요할 때가 있다.
- 제외 규칙은 crm_payments.load 와 같다(월간 12_view_new_payment 와 같은 목록).
- 네이버웍스형 즉시 플러스(W…)는 CRM 에 결제가 없어 view_new_payment 의 w_plus 행에서 넣는다.
- 가입일시 · 결제_전_요금제 · 차량수 는 스냅샷에서 읽는다(BigQuery — 실행마다 사전 승인).
- signup_list.csv(cx_list 출력)를 넘기면 그 주 v4 분류를 비고에 적는다.

2026-12-03 첫 작성. 그 전 주들은 손으로 만들었다(형식은 11월4주차 파일과 같다).
"""
import importlib.util, csv, datetime as dt, os, re, sys, unicodedata

Q = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "92_weekly_signup.py")
spec = importlib.util.spec_from_file_location("w", Q); w = importlib.util.module_from_spec(spec); spec.loader.exec_module(w)
import crm_payments as cp

args = sys.argv[1:]
sep = args.index("--")
week, snap, out = args[0], args[1], args[2]
lists, crm_paths = args[3:sep], args[sep + 1:]
start = dt.date.fromisoformat(week); end = start + dt.timedelta(days=6)
D = dt.date.fromisoformat

# --- CRM 행 합치기 ---------------------------------------------------------
seen, rows = set(), []
for p in crm_paths:
    for r in csv.DictReader(open(p, encoding="utf-8-sig")):
        k = (r["ikey"], r["결제일"], r["결제시각"], r["결제금액"])
        if k in seen: continue
        seen.add(k); rows.append(r)
covered = sorted({r["결제일"] for r in rows})
if not covered or D(covered[0]) > start or D(covered[-1]) < end:
    sys.exit(f"CRM export 가 {start}~{end} 를 다 덮지 못한다: {covered[0] if covered else '-'} ~ {covered[-1] if covered else '-'}")

def excluded(r):
    if r["상태"] != "Complete" or r["신규"] != "Y": return True
    amt = int(r["결제금액"] or 0)
    if r["결제수단"] == "FREE" or amt == 0 or r.get("서비스", "BIZ") == "OIL": return True
    if int(r.get("환불금액") or 0) >= amt: return True
    key = re.sub(r"\s+", "", unicodedata.normalize("NFKC", r["회사명"]).lower()) + " " + r["ikey"].lower()
    return bool(cp.TEST_RE.search(key) or r["ikey"] in w.MANUAL_TEST)

METHOD = {"CARD": "카드", "TRANS": "계좌이체", "VBANK": "가상계좌"}
pays = {}
for r in sorted(rows, key=lambda r: (r["결제일"], r["결제시각"])):
    if excluded(r) or r["ikey"] in pays: continue
    if not (start <= D(r["결제일"]) <= end): continue
    note = []
    if r["계약 시작"] and D(r["계약 시작"]) > D(r["결제일"]):
        note.append(f"계약 시작 {D(r['계약 시작']).month}/{D(r['계약 시작']).day}")
    if int(r.get("환불금액") or 0) > 0:
        note.append(f"부분환불 {int(r['환불금액']):,}원")
    pays[r["ikey"]] = dict(
        c=r["ikey"], n=r["회사명"], lic=int(r["차량 수"] or 0),
        plan="PREMIUM" if r["요금제"] == "프리미엄" else "PLUS",
        months=f"{r['계약기간(개월)']}개월", method=METHOD.get(r["결제수단"], r["결제수단"]),
        amt=int(r["결제금액"]), d=r["결제일"], note=note)

for c, (d, lc) in cp.load_w_plus(w).items():
    if start <= d <= end and c not in pays:
        pays[c] = dict(c=c, n="", lic=lc, plan="PLUS", months="1개월", method="계좌(네이버웍스)",
                       amt="", d=d.isoformat(), note=["네이버웍스 즉시 플러스 — CRM 결제 없음, 첫 관측일을 결제일로"])

if not pays:
    sys.exit("이 주 신규결제 없음")

# --- 스냅샷: 가입일시 · 차량수 · 결제 전날 요금제 -------------------------
codes = ",".join(f"'{c}'" for c in pays)
cur = {q["c"]: q for q in w.bq(f"""
SELECT company_code AS c, company_name AS n, FORMAT_DATETIME('%Y-%m-%d %H:%M:%S', signup_date) AS s,
       IFNULL(vehicle_count, 0) AS vc
FROM `{w.PROJECT}.signup_statistics.view_signup_statistics`
WHERE snapshot_date = '{snap}' AND company_code IN ({codes})""")}
st = ",".join(f"STRUCT('{c}' AS c, DATE_SUB(DATE '{p['d']}', INTERVAL 1 DAY) AS pd)" for c, p in pays.items())
before = {q["c"]: q["pl"] for q in w.bq(f"""
SELECT x.c, ARRAY_AGG(IFNULL(v.plan_detail, '') ORDER BY v.snapshot_date DESC LIMIT 1)[OFFSET(0)] AS pl
FROM UNNEST([{st}]) x
JOIN `{w.PROJECT}.signup_statistics.view_signup_statistics` v
  ON v.company_code = x.c AND v.snapshot_date <= x.pd AND v.snapshot_date >= DATE_SUB(x.pd, INTERVAL 30 DAY)
GROUP BY x.c""")}

v4 = {}
for p in lists:
    for r in csv.DictReader(open(p, encoding="utf-8-sig")):
        v4[r["company_code"]] = (r["v4_분류"], r["가입일시"][:10])

with open(out, "w", encoding="utf-8-sig", newline="") as f:
    wr = csv.writer(f)
    wr.writerow(["company_code", "회사명", "차량수", "라이선스수", "요금제", "계약기간", "결제방식", "금액",
                 "결제일", "가입일시", "가입→결제_일수", "결제_전_요금제", "비고"])
    for p in sorted(pays.values(), key=lambda p: (p["d"], p["c"])):
        q = cur.get(p["c"], {})
        s = q.get("s", "")
        days = (D(p["d"]) - D(s[:10])).days if s else ""
        note = list(p["note"])
        if p["c"] in v4:
            k, sd = v4[p["c"]]
            note.append(f"{sd} 가입 v4 {k}")
        if not q:
            note.append(f"{snap} 스냅샷에 없음")
        wr.writerow([p["c"], p["n"] or q.get("n", ""), q.get("vc", ""), p["lic"], p["plan"], p["months"],
                     p["method"], p["amt"], p["d"], s, days, before.get(p["c"], ""), " · ".join(note)])
print(len(pays), "rows ->", out)

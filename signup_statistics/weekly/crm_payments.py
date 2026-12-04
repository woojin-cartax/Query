"""CRM-PAYMENT export 를 신규결제의 원천으로 쓴다.

스냅샷(요금제 값 변화)으로 잡은 신규결제는 두 가지로 틀린다.
- 이미 유료인 계정이 하루 무료로 찍혔다 돌아오면 신규결제로 잡힌다 (11/12주 N649·H738)
- 계약 시작일이 미래인 가상계좌 결제는 요금제가 아직 안 바뀌어 빠진다 (11/12주 B1029)
CRM export 가 덮는 주(목~수)는 스냅샷 결과를 버리고 CRM 행으로 바꾼다.

제외 규칙은 월간 `../12_view_new_payment.sql` 의 crm 절과 같다 (2026-12-01 맞춤):
상태≠Complete, 신규≠Y, 서비스 OIL, 결제수단 FREE 또는 결제금액 0 (관리자 개설 체험),
전액환불, 테스트 키워드(회사명·코드), 테스트 계정 코드.

네이버웍스형(W…, 가입 즉시 계좌·플러스·1개월)은 CRM 에 결제가 없다. 사용자 결정(2026-12-01)으로
결제로 센다 — load_w_plus 가 월간 뷰의 w_plus 행을 그대로 가져온다(판정 규칙을 한 곳에만 둔다).
"""
import csv, datetime as dt, re, unicodedata

D = dt.date.fromisoformat
TEST_RE = re.compile(r"(영티포|카택스|테스트|4424|유진의|조훈|낙현회사|낙형회사|퍼피또리)")  # 12 와 같게


def load(paths, test_codes=()):
    rows = []
    for p in paths:
        with open(p, encoding="utf-8-sig") as f:
            rows += list(csv.DictReader(f))
    days = [D(r["결제일"]) for r in rows]
    paid = {}
    for r in sorted(rows, key=lambda r: (r["결제일"], r["결제시각"])):
        if r["상태"] != "Complete" or r["신규"] != "Y": continue
        amt = int(r["결제금액"] or 0)
        if r["결제수단"] == "FREE" or amt == 0 or r.get("서비스", "BIZ") == "OIL": continue
        if int(r.get("환불금액") or 0) >= amt: continue  # 전액환불. 부분환불은 센다
        key = re.sub(r"\s+", "", unicodedata.normalize("NFKC", r["회사명"]).lower()) + " " + r["ikey"].lower()
        if TEST_RE.search(key) or r["ikey"] in test_codes: continue
        paid.setdefault(r["ikey"], (D(r["결제일"]), int(r["차량 수"] or 0)))
    return days, paid


def covered_weeks(days, wk):
    """CRM 행이 있는 주(목~수) 전체를 CRM 이 덮는다고 본다 — export 는 주 단위로 받는다."""
    return {wk(d) for d in days}


def override(snap_paid, crm_paid, weeks, wk, keep=lambda c, d: True):
    """덮는 주의 스냅샷 결제를 지우고 CRM 결제를 넣는다. keep 으로 대상 계정을 거른다(90일내 등)."""
    out = {c: v for c, v in snap_paid.items() if wk(v[0]) not in weeks}
    for c, (d, vc) in crm_paid.items():
        if wk(d) in weeks and keep(c, d):
            out.setdefault(c, (d, vc))
    return out


def load_w_plus(w):
    """네이버웍스형 즉시 플러스 계정 {code: (첫 관측일, 라이선스)}. BigQuery 를 읽는다."""
    return {q["c"]: (D(q["d"]), int(q["lc"] or 0)) for q in w.bq(f"""
SELECT company_code AS c, FORMAT_DATE('%Y-%m-%d', pay_date) AS d, license_count AS lc
FROM `{w.PROJECT}.signup_statistics.view_new_payment` WHERE source = 'w_plus'""")}


def add_w_plus(paid, wp, keep=lambda c, d: True):
    """W 계정 결제를 넣는다. 이미 있으면(CRM 결제 등) 그대로 둔다."""
    out = dict(paid)
    for c, v in wp.items():
        if keep(c, v[0]): out.setdefault(c, v)
    return out

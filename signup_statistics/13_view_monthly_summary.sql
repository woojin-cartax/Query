/* ============================================================================
   13. view_monthly_summary — 월간 가입 · 신규결제 (리포트 첫 번째 표)
   ----------------------------------------------------------------------------
   `signup_90days.view_signup_90days_monthly_summary`(08) 를 대체한다. 컬럼 이름을
   그대로 두어 시트는 연결 대상만 바꾸면 된다.

   가입 쪽은 08 과 같다 — 그 달 가입, 테스트·탈퇴·중복 제외(signup_90days 06 판정).
   결제 쪽만 바뀐다:
     08  paid_count = 그 달 가입 기업 중 월말 유료        (가입 코호트, 월말 고정)
     13  paid_count = 그 달에 생애 첫 결제를 한 회사 수    (가입월 무관, 12_view_new_payment)

   그래서 paid_conversion_rate 는 「전환율」이 아니라 신규결제 ÷ 가입 — 분자와 분모가
   다른 회사 집합이다. 이름은 시트 호환 때문에 남긴다.

   paid_source: 'crm' 이면 확정, 'snapshot' 이 섞이면 잠정(진행 중인 달).
   ========================================================================= */

CREATE OR REPLACE VIEW `carbiz-6f7fc.signup_statistics.view_monthly_summary` AS
WITH s AS (
  SELECT ref_month, signup_count, avg_license_all, license_total, vehicle_count
  FROM `carbiz-6f7fc.signup_90days.view_signup_90days_monthly_summary`
),
p AS (
  SELECT
    pay_month AS ref_month,
    COUNT(*) AS paid_count,
    COUNTIF(plan = 'premium') AS paid_premium_count,
    COUNTIF(plan = 'plus') AS paid_plus_count,
    SUM(license_count) AS paid_license_total,
    COUNTIF(source = 'crm') AS paid_from_crm,
    COUNTIF(source = 'w_plus') AS paid_from_w_plus,
    COUNTIF(source = 'snapshot') AS paid_from_snapshot
  FROM `carbiz-6f7fc.signup_statistics.view_new_payment`
  GROUP BY pay_month
)
SELECT
  s.ref_month,
  s.signup_count,
  SAFE_DIVIDE(p.paid_count, s.signup_count) AS paid_conversion_rate,
  SAFE_DIVIDE(p.paid_license_total, p.paid_count) AS avg_license_paid,
  s.avg_license_all,
  IFNULL(p.paid_count, 0) AS paid_count,
  s.license_total,
  s.vehicle_count,
  p.paid_premium_count,
  p.paid_plus_count,
  p.paid_license_total,
  IF(IFNULL(p.paid_from_snapshot, 0) > 0, 'snapshot', 'crm') AS paid_source,
  p.paid_from_crm,
  p.paid_from_w_plus,
  p.paid_from_snapshot
FROM s
LEFT JOIN p USING (ref_month)
ORDER BY s.ref_month DESC;

/* ============================================================================
   12. view_new_payment — 신규결제 기업. 행 = 회사 1곳의 생애 첫 결제 1건
   ----------------------------------------------------------------------------
   월별 「신규결제」= 그 달에 생애 첫 결제를 한 회사 수. 가입월과 무관하다.
   (예전 signup_90days 08 은 「그 달 가입 + 월말 유료」를 셌다 — 다음 달 결제와
    90일 밖 결제가 빠져 2026-01~11 에 268 대 634 로 벌어졌다. 2026-12-01 대조.)

   출처 셋. source 컬럼에 남는다.

   1) crm — 마감된 달. raw_crm_payment 가 원천이다.
        마감 = export_date 가 속한 달의 전달까지. 12/01 export 면 11월까지 마감.
        제외: 상태 ≠ Complete · 신규 ≠ Y · 서비스 ≠ BIZ(OIL) · 결제수단 FREE(체험 연장)
              · 0원 · 전액환불 · 테스트 계정(04 와 같은 키워드).
        0원 제외로 AJ네트웍스 P799·A1028(8월)·성민주유소 W917(10월)이 빠진다 — 사용자 확인
        2026-12-01 「신규로 안 세도 돼」. FREE 제외로 베스핀 B1054·에스앤씨세인 T1411.

   2) w_plus — 네이버웍스 연동 가입(코드 W…). 가입 즉시 「계좌 · 플러스 · 1개월」로 시작하고
        CRM 에 결제가 남지 않는다. 사용자 결정(2026-12-01): 유료로 본다.
        판정: 가입 다음 날 안에 첫 관측 · 첫 관측부터 plus · 계약유형 계좌 · 1개월.
        결제일 = 첫 관측일.
        스냅샷 이력이 있는 기간(90일 피드 2026-01-26~, 전 고객사 피드 2026-09-15~)만 잡힌다.

   3) snapshot — 아직 마감 안 된 달의 잠정치. 다음 달 CRM 적재 때 crm 으로 바뀐다.
        첫 유료 관측일 = 결제일. 테스트·처음부터 유료(카드 제외)·그 달 말(진행 중이면 최신)
        유료 아님은 뺀다. 재결제(예전 고객이 다시 결제)를 구분하지 못해 CRM 보다
        월 2~8곳 많게 나온다(10월 46 대 39, 11월 32 대 30).

   한 회사가 여러 출처에 걸리면 가장 이른 결제 하나만 남긴다.
   ========================================================================= */

CREATE OR REPLACE VIEW `carbiz-6f7fc.signup_statistics.view_new_payment` AS
WITH closed AS (
  /* 마감 경계: 이 날짜 이전 결제는 CRM 으로 센다 */
  SELECT DATE_TRUNC(MAX(export_date), MONTH) AS open_from
  FROM `carbiz-6f7fc.signup_statistics.raw_crm_payment`
),

crm AS (
  SELECT
    p.company_code, p.pay_date,
    IF(p.plan = '프리미엄', 'premium', 'plus') AS plan,
    p.vehicle_count AS license_count,
    'crm' AS source
  FROM `carbiz-6f7fc.signup_statistics.raw_crm_payment` p, closed c
  WHERE p.pay_date < c.open_from
    AND p.status = 'Complete' AND p.is_new = 'Y' AND p.service = 'BIZ'
    AND p.method != 'FREE' AND p.amount > 0 AND IFNULL(p.refund_amount, 0) < p.amount
    AND NOT REGEXP_CONTAINS(
      CONCAT(REGEXP_REPLACE(LOWER(NORMALIZE(IFNULL(p.company_name, ''), NFKC)), r'\s+', ''),
             ' ', LOWER(p.company_code)),
      r'(영티포|카택스|테스트|4424|유진의|조훈|낙현회사|낙형회사|퍼피또리)')
),

hist AS (
  /* 두 피드를 이어 붙인 일별 이력. 겹치는 날은 둘 다 들어와도 MIN/첫 행 판정에 지장 없다. */
  SELECT company_code, snapshot_date, DATE(signup_date) AS signup, plan_detail,
         contract_type, contract_period, license_count, is_test_account
  FROM `carbiz-6f7fc.signup_90days.view_signup_90days`
  UNION ALL
  SELECT company_code, snapshot_date, DATE(signup_date), plan_detail,
         contract_type, contract_period, license_count, is_test_account
  FROM `carbiz-6f7fc.signup_statistics.view_signup_statistics`
  WHERE snapshot_date >= '2026-09-15'
),

co AS (
  SELECT
    company_code,
    LOGICAL_OR(is_test_account) AS test,
    MIN(signup) AS signup,
    MIN(snapshot_date) AS first_seen,
    MIN(IF(plan_detail IN ('plus', 'premium'), snapshot_date, NULL)) AS first_paid,
    ARRAY_AGG(STRUCT(plan_detail, contract_type, contract_period) ORDER BY snapshot_date LIMIT 1)[OFFSET(0)] AS f
  FROM hist
  GROUP BY company_code
),

month_end AS (
  /* 회사 × 달의 마지막 관측 유료 여부. 진행 중인 달이면 최신 관측 */
  SELECT company_code, DATE_TRUNC(snapshot_date, MONTH) AS m,
         plan_detail IN ('plus', 'premium') AS paid
  FROM hist
  QUALIFY ROW_NUMBER() OVER (PARTITION BY company_code, DATE_TRUNC(snapshot_date, MONTH)
                             ORDER BY snapshot_date DESC) = 1
),

paid_row AS (
  /* 첫 유료 관측일의 요금제·라이선스 + 그 달 말 유료 여부 */
  SELECT co.*, STRUCT(h.plan_detail, h.license_count) AS p, me.paid AS paid_month_end
  FROM co
  JOIN hist h ON h.company_code = co.company_code AND h.snapshot_date = co.first_paid
  JOIN month_end me ON me.company_code = co.company_code AND me.m = DATE_TRUNC(co.first_paid, MONTH)
  WHERE NOT co.test
  QUALIFY ROW_NUMBER() OVER (PARTITION BY co.company_code ORDER BY h.license_count DESC) = 1
),

w_plus AS (
  SELECT company_code, first_paid AS pay_date, 'plus' AS plan, p.license_count, 'w_plus' AS source
  FROM paid_row
  WHERE STARTS_WITH(company_code, 'W')
    AND first_paid = first_seen
    /* 새로 가입한 계정이어야 한다. 전 고객사 피드가 시작된 9/15 에 기존 W 계정 88곳이
       「첫 관측부터 유료」로 한꺼번에 들어와 9월이 127 로 튀었다. */
    AND DATE_DIFF(first_seen, signup, DAY) <= 1
    AND f.plan_detail = 'plus'
    AND STARTS_WITH(IFNULL(f.contract_type, ''), '계좌')
    AND f.contract_period = '1개월'
),

snap AS (
  SELECT company_code, first_paid AS pay_date, p.plan_detail AS plan, p.license_count, 'snapshot' AS source
  FROM paid_row, closed c
  WHERE first_paid >= c.open_from
    AND paid_month_end
    /* 처음부터 유료면 기존 유료 고객이 이력에 들어온 것. 단 가입 당일 카드결제는 진짜 신규(O507) */
    AND (first_paid > first_seen OR STARTS_WITH(IFNULL(f.contract_type, ''), '카드'))
)

SELECT company_code, pay_date, FORMAT_DATE('%Y-%m', pay_date) AS pay_month, plan, license_count, source
FROM (SELECT * FROM crm UNION ALL SELECT * FROM w_plus UNION ALL SELECT * FROM snap)
WHERE company_code NOT IN (SELECT company_code FROM crm)   -- CRM 에 있으면 CRM 행만
   OR source = 'crm'
QUALIFY ROW_NUMBER() OVER (PARTITION BY company_code ORDER BY pay_date, source) = 1;

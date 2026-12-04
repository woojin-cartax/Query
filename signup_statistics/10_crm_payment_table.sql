/* ============================================================================
   10. raw_crm_payment — CRM 결제 export 원본
   ----------------------------------------------------------------------------
   신규결제의 원천은 CRM 이다. 스냅샷은 결제를 직접 보지 못하고 "요금제가 바뀐 날"만
   본다 — 재결제·0원 결제·체험 연장을 결제와 구분하지 못한다(2026-12-01 대조,
   README 「월별 신규결제」).

   CRM 은 자동 피드가 없다. 사람이 CRM 화면에서 CSV 를 내려받아
   `_inbox/CRM-PAYMENT/` 에 두고 `11_crm_payment_load.sh` 로 넣는다.

   원본이다 — 행을 고치지 않는다. 제외 규칙(테스트·FREE·0원·전액환불·OIL)은
   `12_view_new_payment.sql` 에서 건다. 그래야 규칙이 바뀌어도 다시 받지 않는다.

   CREATE ... IF NOT EXISTS — 이미 있으면 아무것도 하지 않는다. DROP 없음.
   ========================================================================= */

CREATE TABLE IF NOT EXISTS `carbiz-6f7fc.signup_statistics.raw_crm_payment` (
  pay_date        DATE    NOT NULL OPTIONS(description = '결제일'),
  pay_time        STRING           OPTIONS(description = '결제시각 HH:MM'),
  service         STRING           OPTIONS(description = '서비스 BIZ / OIL'),
  company_name    STRING           OPTIONS(description = '회사명'),
  company_code    STRING  NOT NULL OPTIONS(description = 'ikey = company_code'),
  plan            STRING           OPTIONS(description = '요금제 플러스 / 프리미엄'),
  vehicle_count   INT64            OPTIONS(description = '차량 수 (결제한 라이선스)'),
  contract_months INT64            OPTIONS(description = '계약기간(개월) 1 / 12'),
  contract_start  DATE             OPTIONS(description = '계약 시작'),
  contract_end    DATE             OPTIONS(description = '계약 종료'),
  amount          INT64            OPTIONS(description = '결제금액'),
  refund_amount   INT64            OPTIONS(description = '환불금액'),
  method          STRING           OPTIONS(description = '결제수단 CARD / VBANK / TRANS / FREE / ...'),
  status          STRING           OPTIONS(description = '상태'),
  is_new          STRING           OPTIONS(description = '신규 Y = 그 회사의 생애 첫 결제'),
  source_file     STRING           OPTIONS(description = '적재한 export 파일명'),
  export_date     DATE             OPTIONS(description = 'export 한 날. 이 날의 전달까지가 마감된 달'),
  loaded_at       TIMESTAMP        OPTIONS(description = '적재 시각')
)
OPTIONS(description = 'CRM-PAYMENT export 원본. 11_crm_payment_load.sh 로 MERGE 적재');

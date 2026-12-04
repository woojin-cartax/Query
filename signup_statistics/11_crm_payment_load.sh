#!/usr/bin/env bash
# CRM-PAYMENT export 1개를 raw_crm_payment 에 MERGE 한다.
#
#   signup_statistics/11_crm_payment_load.sh ../_inbox/CRM-PAYMENT/CRM-PAYMENT-20261201_125421.csv
#
# 같은 파일을 두 번 넣어도 결과가 같다(멱등). 키는 (company_code, pay_date, pay_time, amount).
# 기간이 겹치는 export 를 넣으면 겹친 행은 갱신, 새 행은 추가된다. 지우지 않는다.
#
# 매월 1일: CRM 에서 지난달까지(또는 1월부터) 결제를 export → _inbox/CRM-PAYMENT/ → 이 스크립트.
# export 파일명의 날짜(YYYYMMDD)가 export_date 가 되고, 그 전달까지가 「마감된 달」이다.
set -euo pipefail

f="${1:?CRM-PAYMENT csv 경로}"
name="$(basename "$f")"
[[ "$name" =~ ^CRM-PAYMENT-([0-9]{8})_[0-9]{6}\.csv$ ]] || { echo "파일명 형식 아님: $name" >&2; exit 1; }
d="${BASH_REMATCH[1]}"; export_date="${d:0:4}-${d:4:2}-${d:6:2}"

head -1 "$f" | LC_ALL=C sed $'s/^\xef\xbb\xbf//' | tr -d '\r' | grep -qx '결제일,결제시각,서비스,회사명,ikey,요금제,차량 수,계약기간(개월),계약 시작,계약 종료,결제금액,환불금액,결제수단,상태,신규' \
  || { echo "헤더가 예상과 다름 — CRM export 형식이 바뀌었는지 확인" >&2; exit 1; }

P=carbiz-6f7fc
STG="$P:signup_statistics.stg_crm_payment"
SCHEMA='pay_date:DATE,pay_time:STRING,service:STRING,company_name:STRING,company_code:STRING,plan:STRING,vehicle_count:INTEGER,contract_months:INTEGER,contract_start:DATE,contract_end:DATE,amount:INTEGER,refund_amount:INTEGER,method:STRING,status:STRING,is_new:STRING'

# 1) 스테이징에 통째로(덮어쓰기). 스테이징은 원본이 아니다 — 매번 버린다.
bq load --replace --source_format=CSV --skip_leading_rows=1 --allow_quoted_newlines \
  "$STG" "$f" "$SCHEMA"

# 2) 원본 테이블에 MERGE
bq query --use_legacy_sql=false <<SQL
MERGE \`$P.signup_statistics.raw_crm_payment\` t
USING (
  SELECT s.*, '$name' AS source_file, DATE '$export_date' AS export_date, CURRENT_TIMESTAMP() AS loaded_at
  FROM \`$P.signup_statistics.stg_crm_payment\` s
) s
ON  t.company_code = s.company_code AND t.pay_date = s.pay_date
AND t.pay_time = s.pay_time AND t.amount = s.amount
WHEN MATCHED THEN UPDATE SET
  service = s.service, company_name = s.company_name, plan = s.plan, vehicle_count = s.vehicle_count,
  contract_months = s.contract_months, contract_start = s.contract_start, contract_end = s.contract_end,
  refund_amount = s.refund_amount, method = s.method, status = s.status, is_new = s.is_new,
  source_file = s.source_file, export_date = GREATEST(t.export_date, s.export_date), loaded_at = s.loaded_at
WHEN NOT MATCHED THEN INSERT ROW;

SELECT FORMAT_DATE('%Y-%m', pay_date) m, COUNT(*) n, MAX(export_date) export_date
FROM \`$P.signup_statistics.raw_crm_payment\` GROUP BY m ORDER BY m;
SQL

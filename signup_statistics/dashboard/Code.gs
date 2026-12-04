/* ============================================================================
   월간 가입·신규결제 대시보드 — Apps Script 서버 코드
   ----------------------------------------------------------------------------
   원본은 query 저장소 signup_statistics/dashboard/ 이다. Apps Script 편집기에서
   직접 고치지 말고 여기서 고친 뒤 붙여넣는다(README 「배포」).

   하는 일: BigQuery 뷰 3개를 읽어 JSON 하나로 돌려준다. 월 선택·누적 계산은
   브라우저(index.html)에서 한다. 데이터가 작아서(월 × 요금제 수십 행) 한 번에 받는다.

   결제의 정의는 하나다 — CRM 생애 첫 결제(12_view_new_payment). 가입 코호트의
   「월말 유료」는 결제라고 부르지 않고 「월말 요금제」로만 보여 준다.

   읽기 전용이다. SELECT 만 실행한다. 결과는 30분 캐시한다.
   ========================================================================= */

const PROJECT = 'carbiz-6f7fc';
const FROM_MONTH = '2026-01';
const CACHE_KEY = 'dashboard_v1';
const CACHE_SECONDS = 30 * 60;

const SQL = {
  /* 월 요약: 가입·라이선스·신규결제 (13_view_monthly_summary) */
  monthly: `
    SELECT ref_month, signup_count, license_total,
           paid_count, paid_license_total, paid_source
    FROM \`${PROJECT}.signup_statistics.view_monthly_summary\`
    WHERE ref_month >= '${FROM_MONTH}'
    ORDER BY ref_month`,

  /* 그 달 가입 기업의 월말 요금제 (signup_90days 09) */
  cohortPlan: `
    SELECT ref_month, plan_detail AS plan, company_count, license_total
    FROM \`${PROJECT}.signup_90days.view_signup_90days_monthly_by_plan\`
    WHERE ref_month >= '${FROM_MONTH}'`,

  /* 신규결제 요금제별 — 합이 monthly.paid_count 와 같다 (12_view_new_payment) */
  payPlan: `
    SELECT pay_month AS ref_month, plan,
           COUNT(*) AS company_count,
           SUM(license_count) AS license_total,
           COUNTIF(source = 'snapshot') AS provisional_count
    FROM \`${PROJECT}.signup_statistics.view_new_payment\`
    WHERE pay_month >= '${FROM_MONTH}'
    GROUP BY ref_month, plan`,
};

function doGet() {
  return HtmlService.createTemplateFromFile('index')
    .evaluate()
    .setTitle('월간 가입·신규결제')
    .addMetaTag('viewport', 'width=device-width, initial-scale=1');
}

/** 브라우저가 google.script.run 으로 부른다. refresh=true 면 캐시를 건너뛴다. */
function getDashboardData(refresh) {
  const cache = CacheService.getScriptCache();
  if (!refresh) {
    const hit = cache.get(CACHE_KEY);
    if (hit) return hit;
  }
  const data = {
    monthly: runQuery_(SQL.monthly),
    cohortPlan: runQuery_(SQL.cohortPlan),
    payPlan: runQuery_(SQL.payPlan),
    fetchedAt: new Date().toISOString(),
  };
  const json = JSON.stringify(data);
  try {
    cache.put(CACHE_KEY, json, CACHE_SECONDS);
  } catch (e) {
    // 100KB 를 넘으면 캐시만 건너뛴다. 지금 크기는 수 KB.
  }
  return json;
}

/** SELECT 하나를 실행하고 [{컬럼: 값}] 으로 돌려준다. 숫자 컬럼은 Number 로 바꾼다. */
function runQuery_(sql) {
  let res = BigQuery.Jobs.query({ query: sql, useLegacySql: false, timeoutMs: 30000 }, PROJECT);
  const jobId = res.jobReference.jobId;
  const location = res.jobReference.location;

  let waited = 0;
  while (!res.jobComplete) {
    if (waited > 60000) throw new Error('BigQuery 응답이 60초 안에 오지 않았다: ' + jobId);
    Utilities.sleep(1000);
    waited += 1000;
    res = BigQuery.Jobs.getQueryResults(PROJECT, jobId, { location: location, timeoutMs: 10000 });
  }

  const fields = res.schema.fields;
  let rows = res.rows || [];
  let pageToken = res.pageToken;
  while (pageToken) {
    const page = BigQuery.Jobs.getQueryResults(PROJECT, jobId, { location: location, pageToken: pageToken });
    rows = rows.concat(page.rows || []);
    pageToken = page.pageToken;
  }

  const numeric = { INTEGER: 1, INT64: 1, FLOAT: 1, FLOAT64: 1, NUMERIC: 1, BIGNUMERIC: 1 };
  return rows.map(function (r) {
    const o = {};
    fields.forEach(function (f, i) {
      const v = r.f[i].v;
      o[f.name] = v === null ? null : (numeric[f.type] ? Number(v) : v);
    });
    return o;
  });
}

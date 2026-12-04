# dashboard — 월간 가입·신규결제 (Apps Script 웹앱)

Looker Studio 리포트를 대체하는 사내 대시보드. BigQuery 뷰를 열 때마다 읽는다(30분 캐시).

| 파일 | Apps Script 에서 |
|---|---|
| `Code.gs` | `Code.gs` |
| `index.html` | HTML 파일 `index` |
| `appsscript.json` | 프로젝트 설정 → 「appsscript.json 표시」 켠 뒤 덮어쓰기 |

**원본은 이 폴더다.** Apps Script 편집기에서 고치지 말고 여기서 고친 뒤 붙여넣고 「배포 관리 → 새 버전」.

## 무엇을 보여 주나

- 결제 정의는 하나 — **CRM 생애 첫 결제(가입월 무관)**, `signup_statistics.view_new_payment`.
- 「가입 기업의 월말 요금제」 표는 결제가 아니다. 그 달 가입 기업이 월말에 무슨 요금제였나(signup_90days 09).
  예전 Looker 표의 plus+premium(11월 11곳)과 신규결제(31곳)가 다른 이유가 이것이다.
- 누적 = 기준월이 속한 해의 1월 ~ 기준월. (Looker 는 올해 전체였다 — 진행 중인 달까지 들어갔다.)
- 기본 기준월 = 지난달. 진행 중인 달은 옅은 막대·점선, 결제가 CRM 마감 전인 달은 「잠정」.
- 차트는 2축을 쓰지 않는다. 단위가 다른 값은 차트를 나눴다.

## 읽는 뷰 (SELECT 만)

- `signup_statistics.view_monthly_summary` (13)
- `signup_statistics.view_new_payment` (12)
- `signup_90days.view_signup_90days_monthly_by_plan` (09)

dry-run 기준 새로고침 1회 약 330MB 스캔 상한(≈ $0.002). 캐시로 30분에 최대 1회.

## 배포 (사람이 한다 — 계정 권한·OAuth 동의가 걸린다)

1. script.google.com → 새 프로젝트, 이름 `월간 가입·신규결제` (woojin.jeon@cartax.biz 계정)
2. 위 표대로 파일 3개 붙여넣기. 편집기 왼쪽 「서비스 +」에 BigQuery API 가 보이면 정상(appsscript.json 이 켠다)
3. 편집기에서 `getDashboardData` 를 한 번 실행 → BigQuery 권한 동의
4. 배포 → 새 배포 → 웹 앱. 실행 계정 = 나, 액세스 = cartax.biz 도메인 사용자
5. 받은 URL 을 이 README 「현황」에 적는다

`executeAs: USER_DEPLOYING` — 보는 사람은 BigQuery 권한이 없어도 된다. 쿼리는 배포자 계정으로
`carbiz-6f7fc` 에서 돈다. 집계 숫자만 나가고 개인정보 컬럼은 읽지 않는다.

## 로컬 미리보기

`google.script.run` 을 가짜 데이터로 바꿔 끼운 뒤 정적 서버로 연다. 실데이터를 파일로 저장하지 않는다.

## 현황

- 웹앱 URL: (배포 후 기록)

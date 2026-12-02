# 09. 운영 기초

서버를 띄운 뒤에는 누가 무엇을 했는지 기록하고, 데이터를 백업하고, 키를 주기적으로 바꾸고, root 토큰 없이도 관리할 수 있어야 한다. 이 장에서는 감사 로그, 스냅샷 백업과 복원, 데이터 키 교체, 해제 키 재발급, 관리자 로그인 경로와 root 토큰 재발급을 차례로 해 본다.

학습 목표는 작업마다 무엇이 바뀌는지 구분하고, 결과를 확인한 뒤 다음 작업으로 넘어가는 것이다. [02장의 초기화와 Shamir 봉인 해제](../02-server-and-unseal/README.md), [03장의 정책과 토큰](../03-policies-and-tokens/README.md)을 먼저 익힌다. 개념은 이어지지만 이 장의 저장소는 독립적이다. 앞 장의 해제 키나 토큰을 가져오지 않고 `openbao-study-09` 저장소를 새로 초기화한다. 08장의 static seal 대신 Shamir를 사용한다.

2~4절은 기록과 복원, 5~6절은 키 교체, 7~8절은 관리 권한을 다룬다. 실습은 순서대로 이어진다. 특히 6절에서 정족수를 바꾸므로, 그 뒤에는 **새 해제 키 5개 중 3개**를 사용한다. 아래 출력은 기존 실습 기록이며 이번 재검증 범위는 [검증 기록](../docs/verification.md)에 있다.

## 1. 알아 둘 개념

| 작업 | 바뀌는 것 | 명령 |
| --- | --- | --- |
| 감사 로그 | 감사 대상 API의 요청과 응답을 기록한다. 민감한 문자열은 기본적으로 HMAC으로 바꿔 남긴다 | 설정 파일의 `audit` 블록 |
| 스냅샷 | Raft 저장소 전체를 파일 하나로 저장하고 되돌린다 | `bao operator raft snapshot` |
| 데이터 키 교체 | keyring에 새 데이터 키(term)를 추가한다. 이후 쓰는 데이터는 새 키로 암호화한다 | `bao operator rotate` |
| 해제 키 재발급 | 해제 키 조각을 새로 만든다. 조각 수와 정족수도 바꿀 수 있다 | `bao operator rotate-keys` |
| root 토큰 재발급 | 권한 있는 관리자 토큰으로 시작하고 현재 해제 키 정족수로 승인해 새 root 토큰을 만든다 | `bao operator generate-root` |

`rotate`와 `rotate-keys`는 바꾸는 키의 층이 다르다. `rotate`는 저장 데이터를 암호화하는 개별 데이터 키를 추가한다. keyring은 현재 키와 이전 키를 모아 둔 묶음이고, term은 데이터 키의 세대 번호다. `rotate-keys`는 Shamir 해제 키 체계를 바꾸며 데이터 전체를 다시 암호화하는 명령이 아니다. [08장의 static 키 교체](../08-static-seal/README.md)는 자동 해제에 쓰는 외부 AES 키를 바꾸는 별도 작업이다.

이 자료가 쓰는 2.7.2에서는 해제 키 교체에 `rotate-keys`를 사용한다. `bao operator rekey -h`를 실행하면 `WARNING: this method is deprecated`가 나온다. `rotate-keys`가 2.7.2에서 처음 생긴 것은 아니며, [공식 명령 문서](https://openbao.org/docs/commands/operator/rotate-keys/)는 v2.4.0부터 사용할 수 있다고 설명한다.

## 2. 서버 준비

호스트 PowerShell의 저장소 루트에서 시작한다. [00장의 준비](../00-setup/README.md)를 마친 Linux 컨테이너 환경이 필요하다. 기본 구성은 호스트 포트를 공개하지 않으며 CLI는 `bao` 컨테이너 안에서 실행한다.

```powershell
cd 09-operations
```

**웹도 사용할 때만** 이 장 폴더에서 첫 `docker compose up` 전에 다음 두 줄을 실행한다. 공용 파일이 `BAO_UI=true`를 설정하고 호스트의 `127.0.0.1:18209`를 컨테이너의 8200 포트에 연결한다. 이후의 Compose 명령은 정리까지 같은 PowerShell에서 실행한다.

```powershell
$env:OPENBAO_STUDY_UI_PORT = '18209'
$env:COMPOSE_FILE = 'compose.yaml;../compose.web-server.yaml'
```

CLI만 쓸 때도 다음 시작 명령은 같다.

```powershell
docker compose up -d
docker compose exec bao sh
```

`up -d`는 서버를 백그라운드로 시작하고, `exec bao sh`는 실행 중인 `bao` 서비스 안에 셸을 연다. 이후 `sh` 블록은 이 셸에 입력한다. 먼저 저장소 상태를 본다.

```sh
bao status
```

처음 만든 볼륨이면 `Initialized false`, `Sealed true`다. 봉인 상태의 `bao status`는 프로세스 종료 코드 2를 반환하므로 이 코드만 보고 접속 실패로 판단하지 않는다. `Initialized true`라면 기존 실습 데이터가 있는 것이다. 다시 초기화하지 말고 그 저장소의 키와 진행 상태를 확인한다. 서버에 연결하지 못하면 호스트에서 `docker compose ps -a`와 `docker compose logs bao`를 먼저 본다.

빈 저장소일 때만 초기화한다. 웹으로 초기화하고 해제하려면 [02장](../02-server-and-unseal/README.md)의 4~5절과 같은 절차를 **09장 주소**에서 진행한다. 이 장에서 발급받은 키 3개와 초기 root 토큰을 보관하고, 서로 다른 키 2개를 제출한다. 웹에서 해제를 마쳤다면 아래 `init`과 두 `unseal`을 건너뛰고 **컨테이너 셸에서 `bao login`**부터 이어간다. [09장 웹 UI](http://127.0.0.1:18209/ui/)

<details>
<summary>웹 초기화와 해제 화면 다시 보기</summary>

웹에서 초기화할 때는 02장과 같은 Shamir 3/2 양식을 쓴다. 결과 화면에서 키를 보관한 뒤 서로 다른 두 조각으로 봉인을 해제한다. 웹에서 초기화·해제를 마쳤다면 셸에서도 이 장의 초기 root 토큰으로 로그인한 뒤 이어간다.

![09장과 같은 Shamir 조각 수·정족수 양식](../assets/screenshots/02-initialize.png)

![09장 서버에서 촬영한 Shamir 초기화 결과](../assets/screenshots/02-shamir-result.png)

![첫 번째 해제 키를 제출한 뒤의 진행률](../assets/screenshots/02-unseal-progress.png)

</details>

```sh
bao operator init -key-shares=3 -key-threshold=2
```

`-key-shares=3`은 해제 키 조각 3개를 만들고, `-key-threshold=2`는 서로 다른 조각 2개가 모여야 해제하도록 정한다. 출력의 해제 키 3개와 초기 root 토큰을 이 장의 실습용 메모에 보관한 뒤 해제하고 로그인한다.

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```sh
bao login
```

이 장에서 받은 root 토큰을 입력한다. 로그인이 끝나 셸 프롬프트가 돌아온 뒤 다음 블록을 실행한다.

두 번의 `unseal`에는 서로 다른 해제 키를 넣는다. 두 번째 입력 뒤 `Sealed false`를 확인하고, `login`에는 초기 root 토큰을 넣는다. 해제 키는 저장소를 열고, 토큰은 열린 서버에 보낼 API 요청을 인증한다. root 토큰으로 해제 키를 대신할 수는 없다.

이제 백업과 복원에 쓸 가짜 값을 저장한다.

<details>
<summary>스냅샷에 담을 첫 값을 웹에서 준비하기</summary>

**Secrets Engines → Enable new engine → KV → Next**에서 경로를 `secret`으로 정하고 **Enable Engine**을 누른다. 마운트가 있으면 그대로 연다. **Create secret**에서 경로 `app/db`와 필드 `password=not-a-real-secret-v1`을 입력하고 한 번 저장한다. 여기까지 웹으로 진행했다면 아래 셸의 두 줄을 건너뛴다.

![KV 엔진을 secret 경로에 등록하는 양식](../assets/screenshots/02-engine-path.png)

</details>

```sh
bao secrets enable -path=secret kv-v2
bao kv put secret/app/db password=not-a-real-secret-v1
```

`-path=secret`은 KV v2 엔진을 `secret/`에 등록한다. 같은 경로에 엔진이 이미 있다는 오류가 나면 무조건 삭제하지 말고 이전 실행에서 어디까지 진행했는지 확인한다. 여기부터 6절까지는 초기 root 토큰으로 작업한다.

## 3. 감사 로그

[server.hcl](server.hcl)의 `audit "file" "to-file"` 블록이 `/openbao/logs/audit.log`에 감사 로그를 쓴다. `file`은 장치 종류, `to-file`은 장치 이름이다. 실제 저장 경로는 블록 안의 `options.file_path`가 정한다. 이 파일은 [compose.yaml](compose.yaml)의 `bao-logs` 볼륨에 있으므로 컨테이너를 다시 만들어도 볼륨을 지우지 않으면 남는다. 새 빈 볼륨은 이미지에 있는 `/openbao/logs` 디렉터리의 소유권을 이어받도록 연결했다.

감사 로그가 모든 API 경로를 기록하는 것은 아니다. [공식 감사 장치 문서](https://openbao.org/docs/audit/)는 `sys/init`, `sys/seal-status`, `sys/seal`, `sys/unseal`, `sys/leader`, `sys/health`, `sys/storage/raft/bootstrap`, `sys/storage/raft/join`을 제외 경로로 설명한다. 리스너가 인증 없는 접근을 허용한 경우에는 `sys/metrics`, `sys/pprof/*`, `sys/in-flight-req`도 제외된다. 따라서 로그에 해제 기록이 없다는 이유만으로 봉인 해제를 하지 않았다고 판단할 수 없다.

계속 `bao` 컨테이너 셸에서 장치를 조회하고 값을 읽는다.

```sh
bao audit list -detailed
bao kv get -field=password secret/app/db
grep -c not-a-real-secret /openbao/logs/audit.log
tail -n 1 /openbao/logs/audit.log
```

`audit list -detailed`에서는 `to-file/` 장치의 종류와 파일 경로를 확인한다. `-detailed`는 추가 설정을 함께 보여 준다. `kv get -field=password`는 저장한 필드 하나만 출력한다. `grep -c`는 문자열이 포함된 **줄 수**를 세고, `tail -n 1`은 마지막 한 줄을 보여 준다.

**웹 조회도 감사 로그에 남는지** 보려면 09장 UI에서 **Method → Token**으로 이 장의 초기 root 토큰을 입력한다. 비밀을 열기 전에 컨테이너 셸에서 현재 로그 줄 수를 기록한다.

```sh
audit_lines=$(wc -l < /openbao/logs/audit.log)
```

웹에서 **Secrets Engines → secret/ → app/ → db**를 열어 **Secret** 탭에서 버전 1의 `password`를 확인한다. 값을 다시 저장할 필요는 없다. 같은 셸로 돌아와 방금 추가된 줄 중 KV 값의 경로가 들어간 기록을 찾는다.

감사 로그와 맞춰 볼 화면이다. 경로 `app/db`와 버전 1을 확인한 뒤 셸 로그의 `request.path`에서 `secret/data/app/db`를 찾는다.

![감사 로그의 조회 기록과 대조할 app/db 버전 1 화면](../assets/screenshots/09-audited-read.png)

```sh
tail -n "+$((audit_lines + 1))" /openbao/logs/audit.log | grep -E '"path"[[:space:]]*:[[:space:]]*"secret/data/app/db"'
```

출력에서 `request.operation`이 `read`인 줄을 본다. 같은 `request.id`에 `type`이 각각 `request`와 `response`이면 한 번의 조회에 대응하는 기록이다. 웹은 화면을 그리면서 다른 API도 호출하므로 로그의 마지막 한 줄만으로는 방금 읽은 비밀 경로를 식별하기 어렵다. 장치 설정은 `server.hcl`에서, 로그 원문과 아래 HMAC 비교는 셸에서 확인한다.

기존 실습에서 `grep` 결과는 `0`이었다. 이 결과는 예제의 `not-a-real-secret` 문자열이 평문으로 검색되지 않았다는 뜻이다. `grep`는 일치가 없으면 종료 코드 1을 반환하지만 이 검색에서는 기대 결과다. 로그 파일을 읽지 못한 오류와는 구별한다. 마지막 JSON 줄에서는 `type`이 요청인지 응답인지, `request.path`가 어떤 API인지, 토큰과 응답 문자열이 `hmac-sha256:...`로 기록되는지 살펴본다.

HMAC은 장치마다 가진 비밀값을 사용해 만든 비교용 지문이다. 원문으로 복호화하는 암호문이나, 앱에서 출력하는 단순 SHA-256과는 다르다. 특정 문자열과 비교하려면 **같은 감사 장치**의 API로 HMAC을 구한다.

<details>
<summary>웹에서 감사 장치와 HMAC 확인하기</summary>

관리자 Console에서 `read sys/audit`로 장치 경로 `to-file/`를 찾는다. 이어서 `write sys/audit-hash/to-file input=not-a-real-secret-v1`로 같은 장치의 HMAC을 구한다. 로그 파일에서 이 지문을 찾는 단계는 셸에서 이어간다.

![감사 장치의 경로와 타입을 조회한 웹 콘솔](../assets/screenshots/09-audit-devices.png)

![to-file 장치로 예제 문자열의 HMAC을 계산한 응답](../assets/screenshots/09-audit-hash.png)

</details>

```sh
bao write -field=hash sys/audit-hash/to-file input=not-a-real-secret-v1
grep -c "$(bao write -field=hash sys/audit-hash/to-file input=not-a-real-secret-v1)" /openbao/logs/audit.log
```

`-field=hash`는 계산 결과만 출력하고, `input`에는 비교할 원문을 넣는다. 두 번째 명령의 `$(...)`는 안쪽 명령의 출력을 받아 `grep`의 검색 문자열로 넘긴다. 기존 실습에서는 1 이상이 나왔다. HMAC 계산 요청도 로그에 남으므로 이 숫자가 비밀 조회 횟수는 아니다. 특정 조회를 추적하려면 `request.path`와 `request.id`, 요청·응답의 `type`을 함께 맞춘다.

민감한 문자열은 기본적으로 HMAC 처리되지만 숫자·불리언이나 예외로 설정한 필드는 같은 방식으로 가려지지 않는다. 평문 문자열 하나를 찾지 못한 결과를 전체 로그의 비밀 유출 검사로 확대하지 않는다. 장치를 없앴다가 같은 이름으로 다시 만들면 HMAC 비교에 쓰는 값도 달라질 수 있으므로 이전 로그와 비교할 때 주의한다.

다음은 **거부를 관찰하는 명령**이다. 현재 실습 설정에서 감사 장치를 API로 추가하려고 하면 거부된다.

```sh
bao audit enable -path=api-file file file_path=/openbao/logs/api.log
```

```text
* cannot enable audit device via API; use declarative, config-based audit device management instead
```

`-path=api-file`은 추가하려는 장치 이름이고, `file_path`는 그 장치가 쓸 파일이다. 이 실습에서는 감사 장치를 설정 파일로 선언한다. 설정을 반영할 때 재시작하는 경로를 사용하며, Shamir 서버를 재시작했다면 다시 해제해야 한다. [선언형 감사 설정 문서](https://openbao.org/docs/configuration/audit/)는 재시작 외에 `SIGHUP`으로도 선언의 추가·제거를 반영한다고 설명한다. 여기서는 `SIGHUP`이나 기존 장치 설정 변경의 세부 동작을 시험하지 않았다.

## 4. 스냅샷 저장과 복원

스냅샷은 Raft 저장소 상태를 되돌리기 위한 백업이다. KV 한 항목의 이전 버전을 읽는 것과 달리 저장소 전체를 대상으로 한다. 별도 볼륨의 감사 로그, 호스트의 HCL 설정 파일, 외부 seal 키 파일까지 함께 백업하는 명령은 아니다.

![v1 상태를 스냅샷으로 저장하고 v2로 바꾼 뒤 같은 서버에 복원하면 Raft 상태가 v1 시점으로 되돌아가는 변화도](../assets/diagrams/ch09-snapshot.png)

복원은 KV 한 필드만 골라 덮어쓰는 작업이 아니다. 별도 감사 로그 볼륨·호스트 설정·외부 키 파일은 이 백업 범위에 넣지 않는다. 아래의 같은 서버·같은 키 체계 실습을 설명하는 상태도이며 다른 서버 복구 검증을 뜻하지 않는다. [그림을 크게 읽는 HTML](../assets/diagrams/ch09-snapshot.html)

**스냅샷을 저장할 시점은 비밀번호가 v1일 때다.** 웹으로 진행한다면 09장 UI에 초기 root 토큰으로 로그인해 **Monitoring → Raft Storage**를 연다. 서버 한 줄에 **Leader**가 표시되고 **Voter**에 체크가 있는지 본다. 셸의 `bao operator raft list-peers`에서 같은 노드의 주소·리더 상태·투표권을 대조할 수 있다.

웹에서 백업하려면 **Snapshots → Download**를 누른다. 다운로드가 끝나면 호스트의 `09-operations` 아래에 `backup` 폴더를 준비하고 받은 파일을 `backup/before.snap`으로 옮긴다. 기존 파일이 있으면 다른 이름을 택해 복원과 정리에도 그 이름을 쓴다. 웹에서 백업을 마쳤다면 아래 셸의 `snapshot save`와 컨테이너에서 꺼내는 `compose cp`를 건너뛴다. 컨테이너 셸에서 `exit`한 뒤 호스트 PowerShell의 v2 쓰기로 이어간다. [OpenBao 2.7.2 Raft 노드와 스냅샷 메뉴](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/components/raft-storage-overview.hbs)

**Leader**가 표시된 노드에서 **Snapshots** 메뉴를 열면 **Download**가 보인다. v1 상태에서 이 파일을 보관하고 나서 다음 단계의 v2를 저장한다.

![Raft 리더 정보와 열린 Snapshots 메뉴의 Download·Restore 항목](../assets/screenshots/09-snapshots.png)

**셸에서 백업하려면** 현재 해제 상태이고 root로 로그인한 `bao` 셸에서 저장한다.

```sh
bao operator raft snapshot save /home/openbao/before.snap
ls -l /home/openbao/before.snap
```

`save` 뒤에는 저장할 컨테이너 파일 경로를 적는다. `ls -l`로 파일이 생겼는지 확인한 뒤 `exit`로 셸을 나온다. 백업을 서버 밖에 보관하려고 호스트 PowerShell의 `09-operations` 폴더에서 `backup`으로 꺼낸다. 이 폴더는 `.gitignore`에 들어 있지만 민감한 백업이라는 성격은 바뀌지 않는다.

이미 `backup` 폴더가 있으면 `mkdir`는 건너뛴다. `before.snap`이 있으면 용도를 확인하고 다른 이름을 택한다. 아래 명령으로 기존 백업을 덮어쓰지 않도록 한다.

```powershell
mkdir backup
docker compose cp bao:/home/openbao/before.snap ./backup/before.snap
```

`bao:/home/openbao/before.snap`은 `bao` 서비스 안의 파일, `./backup/before.snap`은 현재 장 폴더 아래 호스트 파일이다. 복사에 성공한 뒤 값을 바꾼다.

```powershell
docker compose exec bao bao kv put secret/app/db password=not-a-real-secret-v2
docker compose exec bao bao kv get -field=password secret/app/db
```

`not-a-real-secret-v2`가 나오는지 확인한다. **복원하면 스냅샷 시점 이후에 Raft에 쓴 변경이 되돌아간다.** 이 장의 서버에 이 장에서 보관한 v1 스냅샷을 사용하고, 웹이나 셸 중 한 곳에서만 복원한다.

**웹으로 복원하려면** 같은 **Raft Storage → Snapshots → Restore**에서 호스트의 `before.snap`을 선택한다. **Force restore**를 해제한 상태로 **Restore**를 한 번 누르고 오류가 없는지 확인한다. 이 경우 아래 `compose cp`와 `snapshot restore`를 건너뛰고 PowerShell에서 상태와 값을 조회한다. [OpenBao 2.7.2 복원 화면](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/components/raft-storage-restore.hbs)

처음 보관한 스냅샷 파일명이 맞는지 확인한다. 같은 클러스터를 복원하는 이 실습에서는 **Force restore**가 비어 있다.

![before.snap을 선택하고 Force restore를 끈 복원 양식](../assets/screenshots/09-restore-form.png)

**셸로 복원하려면** 호스트 파일을 컨테이너로 복사한 뒤 복원한다.

```powershell
docker compose cp ./backup/before.snap bao:/tmp/before.snap
docker compose exec bao bao operator raft snapshot restore /tmp/before.snap
```

어느 쪽에서 복원했든 다음 명령으로 같은 결과를 확인한다. 웹에서도 **secret/ → app/ → db**를 다시 열면 최신 버전이 1이고 `password`가 v1이다.

복원 뒤 같은 경로를 다시 열었다. 방금 기록한 v2가 최신 목록에서 사라지고 **Version 1**이 다시 최신이다.

![웹 스냅샷 복원 뒤 app/db에서 확인한 최신 Version 1](../assets/screenshots/09-restored-kv.png)

```powershell
docker compose exec bao bao status
docker compose exec bao bao kv get -field=password secret/app/db
```

`restore`가 실패했다면 마지막 조회가 성공해도 복원 성공으로 판단하지 않는다. 각 명령의 오류를 먼저 확인한다. 복원 직후 일시적으로 조회하지 못하면 `status`와 서버 로그에서 봉인·활성 상태를 확인한 뒤 조회한다. 기존 실습에서는 같은 서버·같은 키 체계로 복원해 열린 상태에서 마지막 명령이 `not-a-real-secret-v1`을 출력했다. Raft가 스냅샷 시점으로 돌아갔음을 이 값으로 확인한 것이다. 감사 로그나 호스트 설정까지 되돌아간 것은 아니다.

스냅샷에 담긴 데이터도 저장소와 같이 암호화된 상태다. 다른 서버에 복원하거나 키를 바꾼 뒤 복원하는 경우는 이 자료에서 시험하지 않았다. 키 불일치를 만났다고 `-force`를 덧붙이지 말고 백업 시점의 키 체계와 복원 조건부터 확인한다.

## 5. 데이터 키 교체

앞 절의 복원 뒤 `Sealed false`이고 root 토큰이 유효한 상태에서 진행한다. PowerShell에서 `bao` 셸로 다시 들어간다.

```powershell
docker compose exec bao sh
```

<details>
<summary>데이터 키의 교체 전후 비교</summary>

웹에서 교체하려면 root Console에서 `read sys/key-status`, `write -f sys/rotate`, `read sys/key-status` 순으로 실행한다. 앞뒤 응답의 `term`이 1만큼 늘었는지 확인한다. 웹에서 교체했다면 아래 셸에서는 `rotate`를 건너뛰고 상태와 KV 값을 조회한다. 셸에서 이미 교체했다면 웹에서는 조회만 한다.

![교체 직전 데이터 키의 term](../assets/screenshots/09-key-status.png)

![웹 콘솔에서 데이터 키 교체에 성공한 응답](../assets/screenshots/09-key-rotate.png)

![교체 뒤 같은 조회에서 한 세대 높아진 term](../assets/screenshots/09-key-status-next.png)

</details>

```sh
bao operator key-status
bao operator rotate
bao operator key-status
bao kv get -field=password secret/app/db
```

첫 `key-status`는 현재 세대를 조회하고, `rotate`는 새 데이터 키를 추가하며, 다음 `key-status`는 변경을 확인한다. 기존 실습의 `Key Term`은 1에서 2로 올라갔다. 이미 교체를 했다면 숫자 자체보다 실행 전후에 한 세대가 늘었는지 비교한다.

keyring에는 이전 데이터 키도 남아 있어서 예전에 쓴 값도 그대로 읽힌다. 이후 새로 쓰는 데이터는 새 키로 암호화된다. 교체는 서버를 멈추지 않고 진행되며, 해제 키 조각 수와 API 로그인 토큰은 바꾸지 않는다.

## 6. 해제 키 다시 만들기

해제 키를 가진 사람이 바뀌거나 키가 노출됐다고 의심되면 해제 키를 새로 만든다. 계속 해제된 `bao` 셸에서 root로 진행한다. **교체 승인에는 기존 키 3개 중 2개**, 교체 후 봉인 해제에는 **새 키 5개 중 3개**가 필요하도록 바꿔 본다.

```sh
bao operator rotate-keys -init -key-shares=5 -key-threshold=3
```

`-init`은 교체 절차를 시작하는 옵션이며 이 명령만으로 교체가 끝나지는 않는다. `-key-shares=5`, `-key-threshold=3`은 교체 후의 수를 정한다. 출력의 `Nonce`는 이번 교체 작업을 구별하는 식별자이지 해제 키가 아니다. `Progress 0/2`의 2는 기존 키의 승인 정족수다.

아래 `<nonce>`는 꺾쇠까지 지우고 출력의 실제 `Nonce`로 바꾼다. 따옴표는 남긴다. 각 명령이 입력을 기다리면 **서로 다른 기존 해제 키**를 하나씩 넣는다.

```sh
bao operator rotate-keys -nonce="<nonce>"
```

입력창에는 이 작업에서 요구하는 현재 해제 키 조각 하나만 넣고 응답을 기다린다.

```sh
bao operator rotate-keys -nonce="<nonce>"
```

입력창에는 이 작업에서 요구하는 현재 해제 키 조각 하나만 넣고 응답을 기다린다.

두 번째 입력이 끝나면 새 키 5개(`Key 1` ~ `Key 5`)가 출력된다. **새 키는 별도 메모에 적고, 기존 키 3개도 ‘이전 키’로 구분해 보존한다.** 다음 실패 실험에서 이전 키를 써야 하므로 메모를 덮어쓰면 안 된다. 새 키를 모두 보관하지 못했다면 봉인 실험으로 넘어가지 않는다.

이제 이전 키가 현재 저장소를 열지 못하는지 본다. 첫 명령으로 서버를 봉인하므로 이후 API 작업은 다시 해제할 때까지 할 수 없다. 다음 세 번의 입력에는 이전 키 1, 2, 3을 넣는다.

```sh
bao operator seal
```

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

현재 해제 정족수는 이미 3으로 바뀌었다. 이 실습에서는 이전 조각을 넣어도 `Unseal Progress`가 오르지만, 세 번째에서 아래 오류가 났다. 진행률이 오른다는 사실은 조각이 현재 키 체계에 맞다는 증거가 아니다.

```text
* unable to retrieve stored keys: invalid key: failed to decrypt keys from storage: cipher: message authentication failed
```

이 오류는 의도한 실패다. 잘못 모은 조각이 다음 입력에 섞이지 않도록 `-reset`으로 해제 진행 상태만 지운다. 저장소 데이터를 초기화하는 명령이 아니다. 이어서 **새 키 중 서로 다른 3개**를 넣는다.

```sh
bao operator unseal -reset
```

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

마지막 입력 뒤 `Sealed false`가 되는지 확인한다. 새 키로 해제한 뒤에 비교 실험용 이전 키 메모를 정리한다. 다만 4절 스냅샷은 교체 전에 만들었으므로 그 백업을 계속 보존하려면 당시 키 자료의 보존 여부도 함께 판단한다. 이 실습은 곧 백업까지 삭제하며, 교체 전 스냅샷 복구는 시험하지 않았다. 이후 8절의 root 생성 승인에도 새 키 3개를 사용한다.

## 7. root 토큰 없이 관리하기

이 장의 초기 root 토큰은 모든 권한을 가지고 만료되지 않는다. 초기 설정을 마치면 폐기하고, 평소에는 관리자 정책을 가진 로그인으로 관리한다. **root 토큰을 폐기하기 전에 관리자 로그인이 되는지 먼저 확인해야 한다.** 지금은 새 해제 키로 열린 `bao` 셸에서 초기 root 토큰을 계속 사용하는 상태다.

먼저 관리자 정책과 userpass 사용자를 만든다. 이 `admin`은 OpenBao에 등록하는 사용자이며 Linux 계정이 아니다.

<details>
<summary>웹에서 관리자 정책과 계정 만들기</summary>

root 창에서 **Policies → ACL Policies → Create ACL policy**를 열고 이름을 `admin`으로 지정한다. 이 장의 [관리자 정책](policies/admin.hcl) 본문을 넣고 저장한다. **Access → Authentication methods → Enable new method**에서 **Username & Password**를 선택한다. **Next**를 눌러 경로가 `userpass`인지 확인하고 **Enable Method**로 마친다. 이미 등록한 정책이나 마운트는 해당 목록에서 확인하고 넘어간다.

![Username & Password 인증 방식을 고른 화면](../assets/screenshots/09-userpass-choice.png)

![기본 Path가 userpass인 인증 방식 등록 양식](../assets/screenshots/09-userpass-path.png)

관리자 Console에서 다음 줄을 입력한다. 이 장에서 쓸 가짜 비밀번호와 로그인 때 붙일 정책을 함께 등록하는 명령이다. 성공했다면 아래 셸의 등록 명령 세 줄을 건너뛰고 새 비공개 창에서 로그인을 시험한다.

```openbao-console
write auth/userpass/users/admin password=not-a-real-password token_policies=admin
```

![실습 계정 admin에 정책을 지정한 웹 콘솔의 성공 응답](../assets/screenshots/09-create-admin.png)

</details>

```sh
bao policy write admin /policies/admin.hcl
bao auth enable userpass
bao write auth/userpass/users/admin password=not-a-real-password token_policies=admin
```

`policy write`는 파일의 정책을 `admin`이라는 이름으로 등록한다. `auth enable userpass`는 이름·비밀번호 로그인 방식을 활성화하고, `token_policies=admin`은 그 사용자가 로그인해 받을 토큰에 정책을 붙인다.

웹으로 확인하려면 root로 로그인한 화면의 **Access → Authentication methods**에서 `userpass/`를 찾는다. 별도 비공개 브라우저 창에서 09장 UI를 열어 **Method → Username**을 선택하고 **Username**에 `admin`, **Password**에 `not-a-real-password`를 입력해 **Sign In**을 누른다. 기본 마운트 경로는 `userpass`다. 관리자로 **Secrets Engines → secret/ → app/ → db**의 v1 값을 읽어 본다. 웹 로그인으로 발급된 토큰은 컨테이너의 CLI 토큰과 별개다. root를 폐기하기 전에 다음 셸 절차로 CLI도 관리자로 전환하고 권한을 확인한다. [OpenBao 2.7.2 로그인 방식과 표시 이름](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/helpers/supported-auth-backends.js)

<details>
<summary>관리자 계정으로 전환하는 화면</summary>

root 창의 **Policies**에서 `admin` 규칙을 읽고 **Authentication methods**에서 `userpass/`를 확인한다. 비공개 창에서는 **Username**을 선택해 로그인한다. 그 창에서 `app/db`가 열리는지 확인한 뒤에만 다음 셸 단계로 넘어간다.

![Policies에서 연 admin 정책](../assets/screenshots/09-admin-policy.png)

![인증 방식 목록에 보이는 userpass 마운트](../assets/screenshots/09-userpass-mount.png)

![Username 방식을 선택하고 admin으로 로그인하는 양식](../assets/screenshots/09-userpass-login.png)

![admin 계정으로 로그인한 뒤 조회한 app/db 버전 1](../assets/screenshots/09-admin-read.png)

</details>

현재 CLI의 root 토큰을 셸 변수에 보관한 뒤 관리자로 로그인한다. `bao print token`은 새 토큰을 발급하지 않고 현재 토큰을 읽는다. `$(...)`로 출력값을 받아 변수에 담으므로 토큰을 화면에 따로 출력할 필요가 없다.

```sh
ROOT_TOKEN=$(bao print token)
```

```sh
bao login -method=userpass username=admin
```

비밀번호 입력창에 `not-a-real-password`를 넣는다. 로그인이 끝나 셸 프롬프트가 돌아온 뒤 아래 조회 명령을 실행한다.

```sh
bao token lookup
bao operator key-status
```

로그인에 성공하면 CLI의 저장 토큰이 관리자 토큰으로 바뀐다. 조회 결과의 `policies`가 `[admin default]`이고 `key-status`처럼 `sudo`가 필요한 명령도 실행되면 관리자 경로가 준비된 것이다. 정책의 `sudo`는 특별한 OpenBao API 권한이며 Linux `sudo` 명령과 다르다. 로그인이나 관리자 명령이 실패하면 root를 폐기하지 말고 정책과 인증 설정부터 바로잡는다.

관리자 토큰을 사용하는 상태에서 보관해 둔 root 토큰만 폐기한다.

```sh
bao token revoke "$ROOT_TOKEN"
BAO_TOKEN=$ROOT_TOKEN bao token lookup
bao token lookup
unset ROOT_TOKEN
```

첫 명령이 서버에서 root 토큰을 폐기한다. 두 번째의 `BAO_TOKEN=...`은 그 명령에만 옛 root 토큰을 사용하므로 `permission denied`로 실패해야 한다. 세 번째는 저장된 관리자 토큰이 여전히 유효한지 확인한다. `unset`은 셸 변수만 지우며 서버 토큰을 폐기하지 않는다. root 회수 명령 자체가 실패했다면 변수부터 지우지 말고 오류를 확인한다.

[policies/admin.hcl](policies/admin.hcl)의 `path "*"`는 실습용으로 모든 경로를 허용하므로 root에 가까운 넓은 권한이다. 운영에서는 작업별로 정책을 나누고 MFA나 외부 인증과 연결한다.

## 8. root 토큰이 다시 필요할 때

이 실습의 기본 설정에서는 **권한 있는 관리자 토큰과 현재 해제 키 정족수**가 모두 필요하다. 서버가 해제돼 있고 7절의 userpass 관리자로 로그인한 `bao` 셸에서 시작한다. 해제 키만 보관했다고 관리자 인증까지 대신할 수는 없다.

```sh
bao operator generate-root -init
```

`-init`으로 생성 작업을 시작하면 출력에 `Nonce`와 `OTP`가 나온다. Nonce는 이번 작업의 식별자이고, OTP는 마지막 결과를 가리는 데 쓰는 이번 작업용 값이다. 휴대전화 인증번호를 가져오는 절차가 아니다. 둘을 구분해 메모하고, `<nonce>`를 실제 값으로 바꾼 뒤 6절의 **새 해제 키 중 서로 다른 3개**를 하나씩 넣는다.

```sh
bao operator generate-root -nonce="<nonce>"
```

입력창에는 이 작업에서 요구하는 현재 해제 키 조각 하나만 넣고 응답을 기다린다.

```sh
bao operator generate-root -nonce="<nonce>"
```

입력창에는 이 작업에서 요구하는 현재 해제 키 조각 하나만 넣고 응답을 기다린다.

```sh
bao operator generate-root -nonce="<nonce>"
```

입력창에는 이 작업에서 요구하는 현재 해제 키 조각 하나만 넣고 응답을 기다린다.

세 번째 입력 뒤 `Complete true`와 `Encoded Token`이 나온다. `Encoded Token`은 그대로 로그인할 문자열이 아니다. 아래 `<encoded_token>`과 `<otp>`를 각각 출력값으로 바꾸면 `-decode`와 `-otp`가 결과를 풀어 새 root 토큰 문자열을 출력한다.

```sh
bao operator generate-root -decode="<encoded_token>" -otp="<otp>"
```

출력된 토큰을 다음 명령의 입력으로 받아 확인한다. `read -r NEW_ROOT_TOKEN`을 실행한 뒤 대기하는 입력 줄에 **방금 해석한 토큰 문자열만** 붙여 넣는다. 실제 운영 비밀은 화면 기록이나 셸 기록에 남기지 않는다.

```sh
read -r NEW_ROOT_TOKEN
```

입력 대기 줄에 방금 해석한 새 root 토큰 문자열만 넣고 Enter를 누른다. 셸 프롬프트가 돌아온 뒤 아래 조회 명령을 실행한다.

```sh
BAO_TOKEN="$NEW_ROOT_TOKEN" bao token lookup
```

조회 결과의 `policies`가 `[root]`인지 확인한다. 할 일을 마치면 그 새 토큰으로 자기 자신을 회수하고 변수를 지운다. CLI에 저장된 관리자 토큰은 그대로다.

```sh
BAO_TOKEN="$NEW_ROOT_TOKEN" bao token revoke -self
unset NEW_ROOT_TOKEN
```

2.7.2의 기본 리스너 설정에서 인증 없이 부르는 `sys/generate-root/*`와 `sys/rekey/*`는 각각 `disable_unauthed_generate_root_endpoints`, `disable_unauthed_rekey_endpoints`가 true라 차단된다. CLI는 인증이 필요한 `sys/generate-root-token/*` 경로를 쓴다. 기존 실습 기록에서는 root와 관리자 토큰이 모두 없는 상태에서 CLI가 `403 permission denied`로 시작하지 못했다. 그래서 7절처럼 관리자 로그인 경로를 먼저 만들어 두어야 한다. 이 단계에서 403이 나면 현재 토큰과 정책을 확인한다. 리스너 보안 설정을 완화하는 복구는 이 실습에 포함하지 않는다.

확인 근거: [리스너의 인증 없는 generate-root·rekey 기본값](https://github.com/openbao/openbao/blob/9e0a0d3c3504a0a00b45e61355afac5e35c78379/internal/helper/configutil/listener.go#L172-L189), [CLI가 쓰는 API 경로](https://github.com/openbao/openbao/blob/9e0a0d3c3504a0a00b45e61355afac5e35c78379/api/sys_generate_root.go#L19-L23)

## 9. 정리

`exit`로 컨테이너 셸을 나온 뒤 서버를 띄운 PowerShell의 `09-operations` 폴더에서 정리한다. 다음 `-v`는 이 장의 Raft 데이터와 감사 로그 볼륨까지 지우므로, 보존할 결과가 없을 때 실행한다. 웹 실습에서 설정한 두 환경 변수는 `down`이 끝난 뒤 지운다.

```powershell
docker compose down -v
Remove-Item Env:COMPOSE_FILE, Env:OPENBAO_STUDY_UI_PORT -ErrorAction SilentlyContinue
Remove-Item -LiteralPath .\backup\before.snap
Get-ChildItem -LiteralPath .\backup -Force
```

이 장에서 만든 `before.snap`만 지운다. 파일명을 바꿨다면 실제 만든 파일로 대상을 바꾼다. 마지막 조회에서 폴더가 비었을 때만 폴더도 지우고 루트로 돌아간다. 다른 파일이 있으면 폴더를 통째로 지우지 않는다.

```powershell
Remove-Item -LiteralPath .\backup
cd ..
```

컨테이너 안에 만든 스냅샷 사본은 컨테이너와 함께 제거되고, 호스트 사본은 직접 삭제한다. [00장의 정리 확인](../00-setup/README.md#5-정리-방법)으로 `openbao-study-09` 자원의 잔여 여부를 확인한다. 실습용 토큰·키 메모도 보존할 백업이 없다면 정리한다.

## 10. 확인 질문

직접 생각한 뒤 각 해설을 펼쳐 비교한다.

1. 감사 로그에 비밀값이 평문으로 남지 않는데도, 특정 값이 조회됐는지 어떻게 확인하는가?

<details><summary>해설</summary>

`sys/audit-hash/to-file`로 같은 장치의 HMAC을 구해 검색한다. 검색 줄 수만으로 조회 횟수를 세지는 않는다. HMAC 계산 요청 자체도 기록되므로 `request.path`, `request.id`, `type`을 함께 보아 실제 KV 조회의 요청·응답인지 확인한다. 이 방법도 감사 제외 경로의 호출 여부를 밝혀 주지는 않는다.

</details>

2. `rotate`와 `rotate-keys`는 각각 무엇을 바꾸는가?

<details><summary>해설</summary>

`rotate`는 keyring에 새 데이터 키 세대를 추가해 이후 쓰기에 사용한다. 이전 데이터를 읽을 키는 남긴다. `rotate-keys`는 Shamir 해제 키 체계를 바꾸고 조각 수와 정족수도 바꿀 수 있다. 이 실습에서는 기존 3개 중 2개로 교체를 승인한 뒤, 새 5개 중 3개로 해제한다. 08장의 외부 static seal 키 교체와도 구별한다.

</details>

3. root 토큰을 폐기하기 전에 무엇을 확인해야 하는가? 확인하지 않고 폐기하면 2.7.2에서 무엇이 어려워지는가?

<details><summary>해설</summary>

별도 관리자 로그인에 성공하고 실제 관리자 API 작업까지 가능한지 확인한다. 이 실습의 기본 리스너에서는 인증 없는 root 생성 경로가 차단되며 CLI도 권한 있는 토큰을 요구한다. 관리자 인증 경로를 준비하지 않고 모든 관리 토큰을 잃으면 해제 키 정족수만으로 CLI의 root 생성 작업을 시작할 수 없다.

</details>

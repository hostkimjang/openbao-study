# 문제 해결

실습 중 만나는 오류를 ‘지금 어디에서 막혔는가’에 따라 찾는 부록이다. 목표는 오류 한 줄만 보고 키나 데이터를 바꾸지 않고, 실행 위치·서버 상태·인증·파일을 순서대로 확인하는 것이다. 독립 실습은 아니므로 문제가 난 장의 저장소와 볼륨을 그대로 두고 필요한 항목을 찾아 읽는다. 오류 메시지의 일부를 문서 검색에 넣어도 된다.

아래 표의 원인은 진단 후보다. `permission denied`라도 Unix 소켓의 OS 권한 오류인지 HTTP 403인지에 따라 확인할 대상이 다르다. 긴 오류는 마지막 원인 문구와 함께 읽는다. 새 키 생성이나 볼륨 삭제로 진단을 대신하지 않는다.

호스트 PowerShell 명령은 **문제가 난 장의 폴더**에서 실행한다. `bao` CLI를 직접 입력할 셸은 장마다 다르며 로그인 정보도 실행 사용자·컨테이너마다 따로 저장된다.

| 대상 장 | CLI를 실행할 위치 | 주의할 점 |
| --- | --- | --- |
| 01~04장 | `docker compose exec bao sh`로 연 서버 셸 | 현재 장의 컨테이너·사용자로 로그인한다 |
| 05장 | `docker compose exec ops sh`로 연 운영자 셸 | Agent 컨테이너의 토큰과 운영자 CLI 로그인은 별개다 |
| 06장 | `docker compose exec client sh` | `BAO_ADDR`과 CA 설정이 있는 TLS 클라이언트다 |
| 07장 | 초기화는 `bao`, 권한 비교는 본문의 `member`·`outsider` | 일부 접속 실패는 의도한 비교 결과다 |
| 08~09장 | `docker compose exec bao sh` | 08장의 추가 Compose 파일은 본문과 같은 조합을 사용한다 |
| 10장 | `docker compose exec ops sh` | 서버 소켓과 인증 자료 볼륨을 연결한 운영자 셸이다 |

설명용 `<이름>`은 실제 서비스 이름으로 바꾼다. `powershell` 블록은 호스트, `sh` 블록은 위 표의 컨테이너 셸에 입력한다. 기본 표기는 [00장](../00-setup/README.md)에 있다.

## 1. 서버 상태와 접속

**웹에서 방금 만든 정책이 셸에 없을 때**는 먼저 열린 탭의 포트와 현재 장 폴더를 맞춘다. 03장 정책은 18203, 04장 AppRole은 18204다. 두 장 모두 로그인 문자열이 `root`여도 서버와 데이터는 따로 있다. 해당 장 폴더의 PowerShell에서 `docker compose -f compose.yaml -f ../compose.web-dev.yaml ps`를 실행하면 `web-ui`의 실제 호스트 포트를 볼 수 있다(03~05장). 다른 프로그램이 포트를 쓰고 있다면 이 장의 `OPENBAO_STUDY_UI_PORT`를 빈 포트로 바꾸고 준비 절의 `up -d --no-deps web-ui` 명령을 다시 실행한 뒤 바뀐 주소를 연다.

**로그인은 됐는데 폴더가 열리지 않을 때**는 같은 웹 세션의 Console에서 알고 있는 값의 경로와 목록 경로를 따로 조회한다. 03장의 `app-read`는 값 하나를 읽을 수 있어도 폴더 목록에는 403을 돌려준다. 정상적인 제한 토큰으로 나온 실제 화면은 [03장 허용과 거부](../03-policies-and-tokens/README.md#5-허용과-거부-확인)에서 비교할 수 있다.

| 증상 | 먼저 의심할 원인 | 확인과 대응 |
| --- | --- | --- |
| `* Vault is sealed`, `Code: 503` | 봉인 상태라 비밀 API를 처리하지 못한다. Shamir 서버는 재시작 뒤 다시 봉인된다 | 같은 장 CLI의 `bao status`에서 `Sealed`를 확인한다. Shamir면 해당 저장소의 서로 다른 키를 정족수만큼 입력한다. [02장](../02-server-and-unseal/README.md), static seal은 아래 3절을 본다 |
| `connection refused` | 서버 중지·잘못된 주소·접속 위치에 맞지 않는 리스너 바인딩 | 호스트에서 상태·로그를 먼저 본 뒤 CLI의 `BAO_ADDR`과 리스너 주소를 비교한다. 07장의 다른 컨테이너에서 loopback 리스너에 접근하는 실패는 [의도한 결과](../07-unix-socket/README.md#6-네트워크로는-닿지-않는다)다 |
| `service "<이름>" is not running` | 서비스 중지·기동 실패·프로필 서비스 미기동 | 호스트의 해당 장에서 `docker compose ps -a`와 서비스 로그를 본다. 프로필과 기동 조건은 본문대로 복구한다. 이미 멈춘 컨테이너에는 `exec`로 들어갈 수 없다 |
| 01장에서 `port is already allocated` | 호스트의 공개 포트를 다른 프로그램이 사용 중 | 해당 포트의 사용자를 먼저 확인한다. [01장 Compose](../01-dev-server/compose.yaml)의 `127.0.0.1:8200:8200`은 호스트 IP·호스트 포트·컨테이너 포트 순서다. 변경한다면 가운데 호스트 포트와 호스트 요청 주소를 함께 맞춘다 |

기본 상태 조회는 문제가 난 장의 호스트 PowerShell에서 수행한다.

```powershell
docker compose ps -a
docker compose logs bao
```

`ps -a`의 `-a`는 종료된 컨테이너도 보여 준다. `Up`만으로 서버 API가 준비됐거나 저장소가 해제됐다고 판단하지 않는다. 10장의 프로필 서비스는 `docker compose --profile app ps -a`, `docker compose --profile app logs agent app`으로 함께 본다. 05장은 `agent`·`once`, 10장은 `app`처럼 프로필 이름이 다르므로 같은 이름을 모든 장에 붙이지 않는다.

Shamir 서버의 해제는 위 위치 표에 맞는 컨테이너 셸에서 한다.

```sh
bao status
```

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

`unseal`은 해당 장에서 정한 정족수만큼 서로 다른 조각으로 반복한다. 09장에서 해제 키를 바꾼 뒤라면 새 키 3개가 필요하다. `Sealed false`를 확인한 뒤 원래 작업을 다시 한다. `bao status`의 프로세스 종료 코드 2는 봉인, 1은 접속·실행 오류, 0은 해제 상태다. HTTP 503과 같은 종류의 번호가 아니다. 모든 HTTP 503을 봉인으로 단정하지 말고 응답 본문도 확인한다.

## 2. 권한과 인증

| 증상 | 먼저 의심할 원인 | 확인과 대응 |
| --- | --- | --- |
| `* permission denied`, `Code: 403` | 토큰 부재·만료·회수 또는 API 경로 권한 부족 | 같은 CLI에서 `bao token lookup`을 실행한다. 토큰이 유효하면 정책과 요청 경로를 대조한다. 아래 절차와 [03장](../03-policies-and-tokens/README.md)을 본다 |
| 컨테이너를 다시 만든 뒤 갑자기 403 | 컨테이너 안 CLI 로그인 파일이 사라졌을 가능성 | `BAO_TOKEN` 등 현재 토큰의 공급 경로를 확인한 뒤 올바른 컨테이너·사용자로 `bao login`한다. 다른 컨테이너에서의 로그인은 현재 CLI에 적용되지 않는다 |
| `* invalid role or secret ID` | secret-id 소진·만료·회수 또는 role-id와 secret-id의 역할 조합 불일치 | 어느 역할에서 발급했는지와 수명·사용 이력을 확인한다. [04장](../04-approle/README.md)의 올바른 역할로 다시 공급하고 인증 성공을 확인한다 |
| `* wrapping token is not valid or does not exist` | 이미 풀었거나 래핑 TTL이 지났을 가능성 | [04장](../04-approle/README.md)처럼 새로 발급한다. 예정과 다른 소비가 있었다면 전달 경로와 로그도 조사한다. 이 오류만으로 탈취를 확정하지 않는다 |
| `dial unix /run/openbao/api.sock: connect: permission denied` | 소켓·상위 디렉터리의 OS 권한 부족 | 호출 사용자의 `id`와 디렉터리·소켓 모드를 본다. `socket_mode`·`socket_user`·`socket_group` 세 설정과 볼륨 연결을 [07장](../07-unix-socket/README.md)에 맞춰 확인한다 |
| `x509: certificate signed by unknown authority` | 클라이언트가 발급 CA를 신뢰하지 못함 | 06장의 `client` 셸에서 CA 경로와 읽기 권한을 확인하고 `BAO_CACERT` 또는 `-ca-cert`로 해당 CA를 지정한다. [06장](../06-tls-listener/README.md) |
| `x509: certificate is valid for ..., not ...` | 접속 이름·IP가 인증서 SAN과 다름 | [06장](../06-tls-listener/README.md)에서 정한 정상 접속 이름을 사용한다. 이름을 바꿔야 한다면 SAN을 맞춘 인증서 공급이 필요하며 검증을 끄는 것으로 대신하지 않는다 |

HTTP 403은 먼저 토큰 자체가 유효한지, 그 다음 요청 경로의 권한이 있는지 나눠 본다. 같은 컨테이너 셸에서 현재 환경변수 토큰이 설정됐는지 확인한다. 값 자체는 출력하지 않는다.

```sh
if [ -n "${BAO_TOKEN:-}" ]; then echo 'BAO_TOKEN is set'; else echo 'BAO_TOKEN is not set'; fi
bao token lookup
```

`BAO_TOKEN`은 CLI 저장 토큰보다 우선할 수 있다. 만료된 환경변수 토큰을 쓰는 상태라면 `bao login`만 반복해도 원래 오류가 이어질 수 있다. 의도하지 않은 설정임을 확인한 경우에만 현재 셸에서 `unset BAO_TOKEN`으로 지운 뒤 올바른 로그인 경로를 사용한다. 환경변수 삭제는 서버 토큰 회수가 아니다.

`lookup`도 실패하면 토큰 공급·만료·회수 여부를 먼저 확인한다. 성공한다면 `policies`를 보고 필요할 때 `bao policy read 정책이름`으로 허용 경로를 대조한다. 정책을 읽을 권한이 없으면 관리자가 확인한다. KV v2의 CLI `secret/app/db` 조회는 정책에서 `secret/data/app/db`를 검사한다. 로그인 성공이 모든 비밀 조회 권한을 뜻하지 않는다.

기본 로그인 파일 `~/.vault-token`의 `~`는 CLI 실행 사용자의 홈이다. 컨테이너를 **재생성**하면 이 파일이 사라질 수 있지만 같은 컨테이너를 재시작하는 것과는 다르다. 파일 소실만으로 서버 토큰이 회수된 것도 아니다. 특히 10장의 재생성 뒤에는 `ops`에서 이 장의 보관한 root 토큰으로 다시 로그인한다.

## 3. static seal

| 증상 | 먼저 의심할 원인 | 확인과 대응 |
| --- | --- | --- |
| `Error configuring seal "static": error reading file` | 파일 부재·잘못된 경로 연결·읽기 권한 부족 | 오류 끝의 `no such file or directory`와 `permission denied`를 구별한다. 서버 설정 경로·볼륨 연결·실행 UID와 원본 키의 보관 위치를 [08장](../08-static-seal/README.md)과 비교한다 |
| `unknown encoding for AES-256 key` | 키 인코딩·길이·줄바꿈 문제 | **같은 키 내용**을 32바이트 원시값이나 줄바꿈 없는 64자 hex로 공급한다. 기존 기록에서는 줄바꿈이 붙은 base64가 실패했다. [08장](../08-static-seal/README.md) |
| `message authentication failed`가 반복되며 봉인 상태 | 공급한 키 내용이 저장소를 감싼 키와 다를 가능성 | 실제 키 파일과 현재·이전 키 설정을 대조해 원래의 올바른 키로 복구한다. 복구 키 조각으로 잘못된 static 키를 대신할 수 없다 |
| `unknown key id for data` | 저장된 키 ID와 설정된 키 ID·키 파일의 조합 불일치 | [08장 키 교체](../08-static-seal/README.md#9-키-교체)에서 사용한 `current_key_id`, `current_key`, `previous_key`와 실제 키 사본을 함께 대조한다. ID만 새 이름으로 바꾸는 것으로 해결됐다고 판단하지 않는다 |

**이미 초기화한 저장소를 열 원본 키를 새 난수로 덮어쓰지 않는다.** 키 파일이 안 보일 때 먼저 할 일은 원본 사본·마운트·권한을 찾는 것이다. `keytool new`는 새 키를 생성하는 동작이며 분실한 기존 키를 복원하지 않는다. 올바른 키 사본이 없으면 복구 키만으로 저장소를 열 수 없다.

서버가 시작하자마자 종료했다면 `exec bao sh`로 들어갈 수 없다. 호스트에서 `docker compose logs bao`를 읽고, [08장](../08-static-seal/README.md)의 도구 서비스·추가 Compose 파일 조합으로 키 파일과 설정을 확인한다. 키 내용은 화면에 출력하지 않고 경로·파일 존재·권한·보관한 사본의 식별 정보를 확인한다. 복구 뒤에는 `bao status`의 `Sealed false`와 기존 가짜 값 조회까지 확인한다. 컨테이너의 `Up`만으로 해제 성공이라 하지 않는다.

## 4. Agent와 앱

| 증상 | 먼저 의심할 원인 | 확인과 대응 |
| --- | --- | --- |
| `no known secret ID` 반복 | 읽은 secret-id 파일이 제거됐거나 새 공급이 안 됨 | [05장](../05-agent/README.md)의 로그인 상태에서 새 래핑 자료를 공급한다. 10장은 자동 인증 오류를 반복하지 않고 종료하도록 설정했다 |
| `no known role ID`, `role ID file empty` | role-id 파일 부재·빈 파일·잘못된 마운트 | 10장 호스트에서 `docker compose exec ops ls -la /agent/auth`로 파일 상태를 보고, 해제·로그인 뒤 [인증 자료 공급](../10-single-server/README.md#4-첫-기동)을 다시 한다 |
| `service "agent" didn't complete successfully: exit 1` | 10장 Agent 또는 뒤의 회수·파일 검사가 실패해 의존 조건 불충족 | `docker compose --profile app logs agent`에서 첫 오류를 찾고 [10장 기동 절차](../10-single-server/README.md#2-기동-절차)대로 복구한다. 앱 시작을 수동으로 앞당기지 않는다 |
| `run-once: failed to revoke agent token` | 렌더링 뒤 서버 회수 요청이 실패했을 가능성 | 파일 생성 성공과 토큰 회수 실패를 구별한다. 서버 봉인·접속·자기 회수 권한을 확인하고 미회수 토큰을 남은 TTL 동안 유효할 수 있는 것으로 취급한다 |
| `run-once: /secrets/db.json was not rendered` | 앞 실행은 성공 코드였지만 결과 파일이 없거나 비어 있음 | 템플릿 대상 경로·권한과 이번 실행의 렌더링 로그를 확인한다. 빈 파일을 수동으로 만들어 검사를 통과시키지 않는다 |
| Agent는 healthy인데 앱이 이전 값을 쓴다 | 단순 파일 검사·인증 실패 뒤 낡은 파일·앱 재읽기 누락 | 이번 실행의 인증·렌더링 성공과 파일의 기대 버전을 먼저 확인한다. 새 파일이 준비됐을 때만 [05장](../05-agent/README.md) 또는 [10장 재배포](../10-single-server/README.md#6-시나리오-2-값-교체와-재배포) 순서로 앱을 재시작한다 |
| 앱을 재시작했더니 비밀 파일이 사라졌다 | 마지막 공유 tmpfs 사용자 중단, 다른 볼륨 연결, 파일 삭제·권한 문제 | `holder`의 실행 상태와 같은 볼륨 연결 여부, 경로·권한을 먼저 본다. 이미 holder가 있는 10장에서 원인을 ‘holder 부재’로 단정하지 않는다 |

10장의 복구 순서는 서버 상태 확인 → 해제 → `ops` 로그인 확인 → 새 인증 자료 공급 → Agent 실행 → 회수 성공과 최종 종료 코드 확인 → 앱 기동이다. 처음 만든 역할이 남아 있다면 `setup.sh`부터 반복하지 않는다. 서버가 봉인된 채 발급하면 `Vault is sealed`로 실패하므로 먼저 해제한다.

래핑 토큰 5분은 **래핑 발급 시점**부터, secret-id 10분은 **secret-id 발급 시점**부터, Agent 토큰 15분은 **AppRole 로그인 시점**부터 계산한다. 래핑을 풀거나 파일을 복사한다고 시간을 다시 받지 않는다. 10장의 `secret-id` 파일에는 실제 secret-id 대신 래핑 토큰이 들어 있으므로 진단 중 직접 풀어 보면 Agent가 쓸 1회용 응답을 먼저 소비할 수 있다.

Agent 파일이 이미 v2로 바뀌었어도 회수 실패 때문에 최종 실행이 실패할 수 있다. 반대로 오래된 파일이 남아서 단순 파일 검사만 통과할 수도 있다. 파일 존재·Agent 인증·렌더링·토큰 회수·앱 최신 버전 반영을 하나의 성공 표시로 합치지 않는다. `run --rm agent`의 일회성 로그는 종료 뒤 컨테이너와 함께 사라질 수 있으므로 실행 터미널의 오류도 읽는다.

`timeout 60`은 Agent 본체에만 걸린 제한이다. 회수 API가 지연되거나 종료 신호 처리가 늦는 상황에서 전체 60초 완료를 보장하는 설정으로 해석하지 않는다. 해당 장애의 실제 시간·토큰 잔존 확인 범위는 [검증 기록](../docs/verification.md)에서 구분한다.

## 5. 셸과 파일

| 증상 | 먼저 의심할 원인 | 확인과 대응 |
| --- | --- | --- |
| `Command flags must be provided before positional arguments` | 실제 옵션 순서 오류 또는 기존 PowerShell 환경에서 관찰한 인수 분할 | 옵션이 위치 인수보다 앞에 있는지 확인한다. `-옵션=경로.확장자`가 의심되면 같은 명령을 컨테이너 셸에서 비교한다. [00장 명령 표기](../00-setup/README.md#3-명령-표기) |
| 스크립트가 `set: line 1: illegal option -` 같은 오류로 멈춘다 | CRLF 줄바꿈 등 파일 형식 문제 | 편집기의 줄바꿈 표시를 확인해 셸 스크립트를 LF로 저장하고 같은 명령을 다시 수행한다. 단순 저장만으로 원래 작업이 성공했다고 판단하지 않는다 |
| 정리한 줄 알았는데 컨테이너나 볼륨이 남았다 | 다른 장·프로젝트에서 정리했거나 필요한 프로필·추가 Compose 파일을 빠뜨림 | 현재 장 폴더·Compose `name`·사용한 프로필·파일 조합부터 확인한다. [00장 정리 확인](../00-setup/README.md#5-정리-방법)으로 해당 장 자원만 찾는다 |

CRLF는 Windows에서 흔히 쓰는 두 문자 줄바꿈이고, POSIX 셸 스크립트는 LF를 기대한다. `.gitattributes`는 Git의 파일 속성·줄바꿈 규칙을 정하지만 편집기가 방금 저장한 파일까지 자동으로 고쳐 주는 것은 아니다. LF로 저장한 뒤 실패했던 실행 단계와 결과를 다시 확인한다.

정리는 문제를 숨기는 초기화가 아니다. 특히 08장의 원본 키, 09장의 스냅샷·키 메모, 남겨 둬야 할 디스크 볼륨이 있는지 먼저 판단한다. 다른 프로젝트의 볼륨을 지우는 전역 prune이나 광범위한 프로세스 종료 대신, 해당 장에서 실제 사용한 Compose 범위로 정리한다. 삭제 후에도 대상 장의 컨테이너·볼륨·네트워크 잔여 여부를 각각 확인한다.

# 10. 단일 서버 종합 실습

앞 장의 요소를 서버 한 대 구성으로 묶는다. OpenBao는 Raft 저장소와 감사 로그를 쓰고, 운영자와 Agent는 API를 Unix 소켓으로 쓴다. Raft 때문에 둔 TCP 리스너는 127.0.0.1에만 묶었지만 이 주소로도 API가 응답한다([07장 2절](../07-unix-socket/README.md#2-272에서-확인한-두-가지-주의점)). 앱이 시작하기 전에 Agent가 한 번 실행되어 비밀 파일을 만들고, 받은 토큰의 회수를 시도한 뒤 끝난다. 앱은 그 파일만 읽는다.

학습 목표는 ‘서버가 실행 중이다’, ‘비밀 파일이 준비됐다’, ‘앱이 새 파일을 읽었다’를 서로 다른 상태로 확인하는 것이다. [02장의 Shamir 해제](../02-server-and-unseal/README.md), [04장의 AppRole과 응답 래핑](../04-approle/README.md), [05장의 Agent](../05-agent/README.md), [07장의 소켓 권한](../07-unix-socket/README.md), [09장의 감사 로그](../09-operations/README.md)를 먼저 익힌다. 서버와 볼륨은 앞 장과 독립적인 `openbao-study-10`을 쓴다. 이전 장의 키나 토큰은 이 서버에서 사용할 수 없다.

처음 설치와 첫 기동을 마친 뒤 5~8절을 순서대로 진행한다. 값 교체에서 만든 `version=2`를 뒤 시나리오에서도 사용하므로 각 절이 독립 실험은 아니다. 8절은 컨테이너 재생성으로 휘발 상태 소실을 연습하는 모의 훈련이다. 실제 OS 재부팅과 자동 복구, 실제 앱의 DB 연결은 이 자료에서 검증하지 않았다. 아래 출력은 기존 실습 기록이며 이번 재검증 범위는 [검증 기록](../docs/verification.md)에 있다.

## 1. 구성

![운영자가 인증 자료를 공급하고 일회성 Agent가 Unix 소켓으로 OpenBao에서 값을 받아 앱용 tmpfs 파일을 만드는 구성](../assets/diagrams/single-server.png)

[원본 도식 HTML](../assets/diagrams/single-server.html)

| 서비스 | 실행 사용자 | 하는 일 |
| --- | --- | --- |
| `bao` | 100:1000 | 서버. 소켓 `/run/openbao/api.sock`(`0660`, 그룹 1000) |
| `ops` | 100:1000 | 운영자 셸. 해제, 설정, 인증 자료 공급 |
| `agent` | 1001:1000 | 소켓 그룹으로 접속해 `/secrets/db.json`을 만들고 토큰 회수를 시도한다 |
| `app` | 1002:2000 | 소켓 그룹에 속하지 않는다. `/secrets`만 읽는다 |
| `holder` | 65534:65534 | 인증 자료와 비밀 파일의 공유 tmpfs 마운트를 유지한다 |

| 볼륨 | 저장 위치 | 권한 | 재부팅 뒤 |
| --- | --- | --- | --- |
| `bao-data`, `bao-logs` | 디스크 | openbao 소유 | 남는다 |
| `bao-socket` | tmpfs | `0750`, 100:1000 | 비워진다. 서버가 소켓을 다시 만든다 |
| `agent-auth` | tmpfs | `0770`, 100:1000 | 비워진다 |
| `secrets` | tmpfs | `2750`, 1001:2000 | 비워진다 |

`1001:1000`처럼 쓴 숫자는 Linux의 사용자 식별자 UID와 기본 그룹 식별자 GID다. `secrets` 디렉터리의 소유자는 UID 1001이므로 Agent가 파일을 만들 수 있다. 디렉터리 모드 `2750`의 맨 앞 `2`는 setgid다. 새 파일은 Agent의 기본 그룹 1000 대신 **디렉터리의 그룹 2000**을 물려받고, 파일 모드 `0640`이 그룹 읽기를 허용하므로 앱도 읽을 수 있다. 앱 UID 1002에는 쓰기 권한을 주지 않고 볼륨도 읽기 전용 `:ro`로 연결한다.

소켓 디렉터리 `0750`과 소켓 파일 `0660`은 그룹 1000에 접근을 허용한다. 운영자와 Agent는 그 그룹을 쓰지만 앱은 그룹 2000만 쓰며 소켓 볼륨 자체도 연결하지 않는다. Agent가 받은 토큰의 sink는 `/agent/token/token`이다. 이 경로는 Agent 컨테이너 전용 tmpfs여서 앱과 공유하지 않는다. 앱이 받는 `db.json`과 Agent의 인증 토큰을 구별한다.

표의 공유 tmpfs는 local 드라이버의 `driver_opts`로 만든 이름 있는 볼륨이다. `type: tmpfs`와 `device: tmpfs`로 종류를 정하고 `o`에 크기·UID·GID·모드를 전달한다. 각 `size=1m`은 크기 상한이다. 실행 중인 마지막 사용자의 마운트가 해제되면 내용이 사라질 수 있으므로 `holder`가 인증 자료와 비밀 파일 볼륨을 계속 붙들어 둔다. 멈춘 컨테이너 객체나 볼륨 이름이 남아 있다는 사실만으로 내용 보존을 판단하지 않는다.

`agent`와 `app`은 `app` 프로필에 묶었다. `docker compose up -d`만 실행하면 `bao`, `ops`, `holder`만 뜨고, 앱은 준비를 마친 뒤 따로 띄운다.

여기에는 `app`이라는 이름이 세 번 나온다. Compose 서비스 `app`은 파일을 읽는 프로그램, 프로필 `app`은 `agent`와 `app` 서비스를 선택하는 묶음, AppRole 역할 `app`은 서버의 인증 규칙 이름이다. 같은 이름이어도 서로 다른 대상을 가리킨다.

이 장의 앱은 DB에 연결하지 않는 관찰용 프로그램이다. 파일이 있고 비어 있지 않은지 검사한 뒤 버전과 SHA-256 앞 12글자를 출력하고 `sleep infinity`로 대기한다. 해시는 파일 변경을 비교하는 지문이며 암호화나 인증을 대신하지 않는다. JSON 전체의 유효성이나 실제 비밀번호로 접속 가능한지까지 검사하지는 않는다.

### 앞 장의 웹 UI와 10장 셸에서 비교하기

10장의 TCP 주소 `127.0.0.1:8200`은 `bao` 컨테이너 안에서만 닿는다. 브라우저로 비교할 때는 04장과 05장을 각각 해당 장의 [웹 실습 설정](../compose.web-dev.yaml)으로 열고 그 장의 토큰으로 로그인한다. 각 UI에는 해당 장 서버의 데이터가 보인다.

| 앞 장의 UI에서 읽을 것 | 10장 셸에서 확인할 것 |
| --- | --- |
| [04장](../04-approle/README.md)에서 AppRole을 활성화한 뒤 인증 방식 목록에서 `approle/`를 찾는다. | 4절 첫 기동에서 Agent 로그의 `agent token revoked`와 최종 상태 `Exited (0)`를 확인한다. 개별 로그인·조회·회수 요청은 9절의 서버 감사 로그에서 추적한다. |
| [05장](../05-agent/README.md)에서 값을 v2로 바꾼 뒤 **Secrets Engines → secret/ → app/ → db**에서 현재 버전을 읽는다. | 10장 6절에서 `ops`가 소켓으로 v2를 저장한 뒤, 일회성 Agent의 터미널 출력과 앱 재시작 후의 `loaded version=2`를 순서대로 확인한다. 앱(1002:2000)은 소켓이나 토큰 없이 Agent가 쓴 `/secrets/db.json`을 읽는다. |

<details>
<summary>앞 장의 두 화면과 10장 출력 대조하기</summary>

첫 그림은 04장의 인증 방식 목록, 둘째 그림은 05장에서 쓰는 서버 KV 화면이다. 10장에서는 이 두 상태를 Agent 로그와 앱의 `loaded version`으로 연결해 본다.

![비교용 AppRole 인증 방식 목록](../assets/screenshots/04-auth-methods.png)

![비교용 서버 KV 버전 2](../assets/screenshots/05-kv-v2.png)

</details>

## 2. 기동 절차

빈 저장소에 처음 설치할 때만 `init`과 `setup.sh`를 실행한다. 저장소가 남은 상태에서 OpenBao를 다시 켰다면 초기화를 반복하지 않고 해제부터 한다. 비밀 파일까지 사라져 앱을 준비해야 할 때에는 아래 순서를 따른다.

1. OpenBao를 해제한다. Shamir 방식이라 해제 키 보관자가 키를 넣는다.
2. 운영자가 Agent 한 번 실행에 쓸 role-id와 래핑된 secret-id를 공급한다.
3. Agent가 한 번 실행되어 비밀 파일을 만들고 토큰 회수를 시도한다.
4. Agent가 성공했을 때만 앱이 시작한다.

첫 `up`의 3과 4는 Compose의 `depends_on`으로 연결된다. 앱은 `agent`가 종료 코드 0으로 끝나야(`service_completed_successfully`) 시작한다. 이 조건은 현재 시작 경로에 대한 의존 조건이다. `restart app`이 새 Agent 실행이나 새 인증 자료 발급까지 대신하지는 않는다.

![봉인 해제 뒤 운영자가 인증 자료를 공급하고 일회성 Agent가 성공해야 앱이 파일을 읽기 시작하는 기동 단계](../assets/diagrams/ch10-startup.png)

화살표는 다음 단계로 넘어갈 조건을 나타낸다. 빈 저장소의 최초 설치에는 별도의 init·setup이 필요하고, 재기동 때마다 이를 반복하는 것은 아니다. 이 그림은 Compose의 시작 조건과 아래 래퍼를 설명하는 단계도다. [그림을 크게 읽는 HTML](../assets/diagrams/ch10-startup.html)

[agent/run-once.sh](agent/run-once.sh)는 다음 순서로 동작한다.

1. `timeout 60 bao agent ... -exit-after-auth`로 Agent 본체를 실행하고 `rc=$?`로 종료 코드를 보관한다. `-exit-after-auth`는 인증과 sink 기록만 하고 즉시 끝내는 옵션이 아니다. 설정된 템플릿 렌더링도 마친 뒤 종료한다.
2. Agent 종료 코드와 관계없이 `/agent/token/token`이 있고 비어 있지 않으면 그 토큰으로 `bao token revoke -self`를 요청한다. 회수에 성공하면 `agent token revoked`를 남기고, 실패하면 `failed to revoke agent token`을 남기며 최종 종료 코드를 1로 바꾼다. 그 뒤 로컬 sink 파일을 지운다.
3. 앞 단계가 성공이어도 `/secrets/db.json`이 없거나 비어 있으면 실패로 끝낸다. 최종 종료 코드를 Compose에 돌려준다.

**60초는 Agent 명령에 적용한 제한이며 전체 스크립트의 완료 시간 상한이 아니다.** 뒤의 토큰 회수 요청은 그 `timeout` 밖에 있다. 종료 신호에 반응하지 않는 프로세스의 강제 종료까지 별도로 보장하는 설정도 없다. 회수 API 지연과 강제 종료 상황의 실제 소요 시간은 시험하지 않았다.

회수는 서버 요청이 성공해야 완료된다. sink 파일이 없거나 비어 있으면 스크립트는 회수를 건너뛰며, 그 조건 자체를 별도 실패로 바꾸지는 않는다. sink 기록 전 중단, 컨테이너 강제 종료, 서버 접속 불가 상황에서는 서버 토큰이 남을 수 있다. 로컬 파일을 지우는 것만으로 서버 토큰이 폐기되지는 않는다. 이 역할은 로그인 토큰의 초기·최대 TTL을 각각 15분으로 정하므로, 회수되지 않은 토큰은 남은 유효기간 동안 사용할 수 있다고 보고 대응한다.

[agent/agent.hcl](agent/agent.hcl)의 `vault`는 OpenBao Agent에서도 사용하는 서버 접속 설정 이름이다. `auto_auth`의 `exit_on_err = true`는 자동 인증 오류 때 재시도하지 않고 종료하게 한다. 템플릿 쪽의 `exit_on_retry_failure`는 재시도 소진 뒤 종료, `error_on_missing_key`는 참조한 응답 필드 누락을 오류로 다룬다. 자동 인증 실패와 템플릿 실패는 서로 다른 단계다. 마지막 파일 검사는 크기만 확인하므로 **파일이 이번 실행에서 새로 만들어졌는지까지 증명하지는 않는다.**

## 3. 처음 설치

호스트 PowerShell의 저장소 루트에서 시작한다. 이 장은 09장의 관리자 로그인 구성을 통합하지 않았으며, 실습을 단순하게 하려고 **이 장에서 새로 받은 초기 root 토큰을 끝까지 보관**한다. 운영용 권한 분리로 옮길 때는 [09장의 관리자 경로](../09-operations/README.md#7-root-토큰-없이-관리하기)를 별도로 설계해야 한다.

```powershell
cd 10-single-server
docker compose up -d
docker compose exec ops sh
```

`exec ops sh` 이후는 `ops` 컨테이너 셸이다. 이 셸의 `BAO_ADDR`은 `unix:///run/openbao/api.sock`을 가리킨다. 호스트의 같은 경로를 뜻하지 않는다. 먼저 `bao status`로 접속과 저장소 상태를 확인한다.

```sh
bao status
```

빈 볼륨이면 `Initialized false`, `Sealed true`다. 봉인 상태의 프로세스 종료 코드 2는 접속 실패 코드 1과 구별한다. `Initialized true`라면 기존 저장소이므로 초기화하지 말고 그 저장소의 키와 진행 상태를 확인한다. 연결하지 못하면 호스트에서 `docker compose logs bao`로 서버 기동 오류를 찾는다.

빈 저장소일 때 초기화한다.

```sh
bao operator init -key-shares=3 -key-threshold=2
```

해제 키 3개와 root 토큰을 실습용 메모에 옮겨 둔다. `-key-shares=3`은 조각 총수, `-key-threshold=2`는 필요한 서로 다른 조각 수다. 다음 `unseal` 두 번에 서로 다른 해제 키를 넣고, `Sealed false`가 된 뒤 `login`에 초기 root 토큰을 넣는다.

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

그 다음 초기 설정 스크립트를 한 번 실행한다.

```sh
sh /ops/setup.sh
```

[ops/setup.sh](ops/setup.sh)는 04·05장에서 손으로 했던 일을 묶었다. KV v2를 `secret/`에 마운트하고 `secret/app/db`에 `username=app`, `password=not-a-real-secret-v1`을 저장한다. 이어 [app-read 정책](policies/app-read.hcl)을 등록하고 AppRole 인증 방식과 역할 `app`을 만든다. 정책의 `secret/data/app/*`는 KV v2 API 경로다. CLI 경로 `secret/app/db`와 달리 실제 값 조회 경로에 `data/`가 들어간다.

스크립트의 `set -eu`는 명령 실패나 정의하지 않은 변수 사용 때 진행을 멈추게 하지만, 앞서 성공한 설정까지 되돌리지 않는다. 중간 실패 후 같은 스크립트를 반복하면 이미 마운트된 경로에서 다시 멈출 수 있다. 오류가 난 단계와 `bao secrets list`, `bao auth list`, `bao read auth/approle/role/app`으로 기존 상태를 대조한다. **재시작이나 8절 복구 때는 `setup.sh`를 다시 실행하지 않는다.**

## 4. 첫 기동

서버가 해제돼 있고 root로 로그인한 `ops` 셸에서 인증 자료를 공급한다. 먼저 수명이 다른 세 값을 구별한다.

| 값 | 수명과 사용 조건 | 시간이 시작되는 때 |
| --- | --- | --- |
| 래핑 토큰 | 5분, 한 번 풀면 다시 풀 수 없음 | 발급 응답을 래핑한 때 |
| 실제 secret-id | 10분, AppRole 로그인에 1회 사용 | secret-id를 발급한 때. 래핑을 풀 때 새로 시작하지 않음 |
| 로그인 뒤 Agent 토큰 | 초기·최대 TTL 15분, 정상 경로에서는 작업 뒤 즉시 회수 | AppRole 로그인으로 발급한 때 |

래핑 토큰을 푸는 것과 secret-id로 로그인하는 것, 로그인 뒤 토큰으로 KV를 읽는 것은 각각 다른 단계다.

```sh
sh /ops/issue-credentials.sh
```

[ops/issue-credentials.sh](ops/issue-credentials.sh)는 role-id를 읽고, `bao write -wrap-ttl=5m -field=wrapping_token -f ...`로 secret-id 발급 응답을 래핑한다. `-f`는 보낼 필드가 없어도 쓰기 요청을 보내는 CLI 옵션이며, `-field=wrapping_token`은 래핑 토큰 하나만 받는다. **`/agent/auth/secret-id`라는 파일에 들어 있는 것은 실제 secret-id가 아니라 래핑 토큰이다.** Agent가 이 토큰을 풀어 실제 secret-id를 얻는다.

스크립트는 `umask 027`로 새 파일의 다른 사용자 접근을 막고 `.role-id.tmp`, `.secret-id.tmp`에 결과를 받는다. 두 API 요청이 모두 성공한 뒤 각각의 `mv`로 최종 파일명에 옮긴다. 두 번의 이동 전체가 하나의 원자적 작업은 아니며 고정 임시 이름을 쓰므로 이 스크립트를 동시에 여러 번 실행하지 않는다. 이동 중 실패와 동시 실행의 복구는 이 실습에서 시험하지 않았다.

래핑 시점부터 5분 안에 Agent가 래핑을 풀어야 하므로 발급을 마치면 바로 다음 단계로 간다. 만료됐거나 이미 소비한 자료라면 해제·로그인 상태를 확인한 `ops` 셸에서 새로 발급한 뒤 다시 시작한다. `exit`로 셸을 나와 호스트 PowerShell의 `10-single-server` 폴더에서 실행한다.

```powershell
docker compose --profile app up -d
docker compose --profile app ps -a
docker compose --profile app logs agent app
```

`--profile app`은 프로필의 Agent와 앱을 활성화하고, `-d`는 백그라운드 실행을 뜻한다. `ps -a`는 종료된 컨테이너도 보여 주고, `logs agent app`은 두 서비스의 출력을 함께 보여 준다. 기존 실습에서 `agent`는 `Exited (0)`, `app`은 `Up`이었다. 다음 로그의 역할을 나눠 본다.

```text
agent-1  | run-once: agent exited with code 0
agent-1  | run-once: agent token revoked
app-1    | app: started as uid=1002 gid=2000
app-1    | app: loaded version=1 sha256=563b5e50d817
```

`agent exited with code 0`은 Agent 본체의 결과이고 `agent token revoked`는 뒤의 회수 요청 성공이다. 최종 `Exited (0)`까지 확인해야 래퍼가 전체 성공으로 끝났다고 판단할 수 있다. 앱의 `loaded version=1`은 시작할 때 읽은 파일 버전이다. 이 버전이 맞아도 실제 DB 인증까지 성공한 것은 아니다.

Agent가 실패하면 앱을 수동으로 먼저 띄우지 말고 Agent 로그에서 인증·템플릿·토큰 회수 중 어느 단계가 실패했는지 찾는다. 원인을 해결한 뒤 필요하면 새 인증 자료를 발급하고 이 시작 단계를 다시 수행한다. 파일 권한도 호스트에서 본다.

```powershell
docker compose --profile app exec app ls -la /secrets
```

```text
drwxr-s---    2 1001     2000            60 ... .
-rw-r-----    1 1001     2000            70 ... db.json
```

`db.json`의 소유자 1001, 그룹 2000, `-rw-r-----`가 각각 Agent 소유·앱 그룹 읽기·다른 사용자 접근 금지를 뜻한다. 디렉터리의 `s`는 setgid다. 파일 내용은 템플릿의 `.Data.data.username`, `.Data.data.password`, `.Data.metadata.version`에서 만든다. `toJSON`은 문자열의 따옴표와 특수문자를 JSON 규칙에 맞게 표현한다. 권한 확인을 위해 실제 비밀번호를 로그에 출력할 필요는 없다.

## 5. 시나리오 1 앱만 재시작

시작 상태는 서버·파일·앱 출력이 모두 v1인 첫 기동 직후다. 앱만 다시 시작하면 인증 자료를 재발급하지 않고 같은 파일을 다시 읽는지 본다. 호스트 PowerShell의 `10-single-server`에서 실행한다.

```powershell
docker compose --profile app restart app
docker compose --profile app ps -a
docker compose --profile app logs app
```

이 경로에서는 `agent`를 다시 실행하지 않고 앱이 같은 파일에서 `version=1`을 다시 읽는다. 공유 tmpfs를 `holder`가 유지하므로 파일도 남는다. `ps`의 `Exited ... ago`는 경과 시간이라 표시 숫자가 바뀔 수 있다. Agent 재실행 여부를 자세히 비교하려면 재시작 전후에 다음 조회의 컨테이너 ID와 종료 시각을 기록한다.

```powershell
docker compose --profile app ps -a -q agent | ForEach-Object { docker inspect --format '{{.Id}} {{.State.FinishedAt}}' $_ }
```

`-q`는 컨테이너 ID만 내보내고 PowerShell의 `ForEach-Object`가 각 ID를 `inspect`에 넘긴다. `FinishedAt`은 절대 종료 시각이므로 상대 시간 표시와 구별할 수 있다. 새 실행 로그가 없는지도 함께 본다. 이 조회는 상태 확인용이며 Agent를 실행하지 않는다.

## 6. 시나리오 2 값 교체와 재배포

앞 절까지 v1 상태였고 서버가 해제돼 있으며 `ops`의 root 로그인이 유지된 상태에서 진행한다. 호스트 PowerShell에서 저장소 값을 v2로 바꾼 다음 새 인증 자료를 공급한다. 이때 파일과 실행 중 앱이 자동으로 v2가 되지는 않는다.

```powershell
docker compose exec ops bao kv put secret/app/db username=app password=not-a-real-secret-v2
docker compose exec ops sh /ops/issue-credentials.sh
```

발급한 래핑 토큰이 5분 안에 소비되도록 곧바로 Agent만 실행한다. `run`은 4절에서 만든 `agent-1` 서비스 컨테이너와 별개인 일회성 컨테이너를 만든다. `--rm`은 그 일회성 컨테이너를 종료 후 지우며 공유 `secrets` 볼륨은 지우지 않는다. 이번 실행 로그는 명령을 실행한 **현재 터미널 출력**에서 확인한다. `docker compose --profile app logs agent`를 다시 실행하면 남아 있는 기존 서비스 컨테이너의 옛 로그를 볼 수 있으므로 이번 일회성 실행의 결과와 섞지 않는다.

```powershell
docker compose --profile app run --rm agent
```

`run-once: agent exited with code 0`, `agent token revoked`와 명령의 최종 성공을 확인한다. PowerShell에서는 바로 다음에 `$LASTEXITCODE`를 조회하면 일회성 컨테이너의 종료 코드를 확인할 수 있다. 0이 아니면 앱 재시작으로 넘어가지 않는다. 성공했다면 앱을 재시작해 새 파일을 읽게 한다.

```powershell
docker compose --profile app restart app
docker compose --profile app logs app
```

가장 최근 앱 기동 로그가 `version=2`인지 확인한다. `logs`에는 과거 v1 출력도 남을 수 있으므로 이전 줄 하나만 보고 판정하지 않는다. Agent만 먼저 실행하다 실패하면 기존 모의 앱은 재시작하지 않은 채 남는다. 다만 렌더링 뒤 토큰 회수에서 실패했다면 공유 파일은 이미 v2로 바뀌었을 수 있다. **실행 실패가 파일까지 옛 상태로 되돌린다는 뜻은 아니다.**

기존 예시의 `docker compose --profile app up -d --force-recreate app`은 여기서 일회성 실행을 대체하는 확정 절차로 사용하지 않는다. [Compose 공식 옵션](https://docs.docker.com/reference/cli/docker/compose/up/)은 `--force-recreate`와 의존 서비스용 `--always-recreate-deps`를 구별한다. 이 저장소에서는 전자만으로 기존 종료 Agent까지 새로 실행되는 조건을 확인하지 않았다. 앱을 먼저 재생성하면 새 비밀 준비에 실패했을 때 기존 실행 상태도 잃을 수 있으므로, 본문의 ‘Agent 성공 확인 후 앱 재시작’ 순서를 따른다.

## 7. 시나리오 3 OpenBao만 재시작

시작 상태는 저장소·파일·앱 출력이 모두 v2다. 호스트 PowerShell에서 OpenBao 서비스만 재시작한다. 앱·holder·ops는 그대로 둔다.

```powershell
docker compose restart bao
docker compose exec ops bao status
docker compose --profile app ps
```

Shamir 서버인 OpenBao는 `Sealed true`로 돌아온다. 이때 `bao status`의 종료 코드 2는 기대 결과다. 앱은 계속 `Up`이고 처음 찍은 v2 로그 뒤에서 대기한다. 모의 앱이 OpenBao를 재조회하지 않는 구조를 보는 것이며 실제 DB 연결의 지속성을 시험하는 절차는 아니다.

이 상태에서 다음 발급 명령은 **봉인 오류로 실패하는 것이 정상**이다.

```powershell
docker compose exec ops sh /ops/issue-credentials.sh
```

```text
* Vault is sealed
```

이 실패 경로에서는 스크립트의 첫 API 요청부터 거절되므로 기존 최종 인증 파일을 바꾸기 전에 멈춘다. 이후 임시 파일은 종료 처리로 정리한다. 모든 파일 이동 장애에서도 기존 파일 두 개가 함께 보존된다는 보장은 아니다.

호스트 PowerShell에서 서로 다른 이 장의 해제 키 2개를 넣는다.

```powershell
docker compose exec ops bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```powershell
docker compose exec ops bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```powershell
docker compose exec ops bao status
```

`Sealed false`가 되면 새 발급이 가능하다. `ops` 컨테이너를 재생성하지 않았으므로 CLI 로그인 파일도 남아 있다. 토큰이 유효하다면 로그인부터 반복할 필요는 없다. 새 값을 배포하려면 6절처럼 발급 → 일회성 Agent 성공 → 앱 재시작 순서를 따른다.

## 8. 시나리오 4 서버 재부팅

시작 상태는 7절에서 다시 해제한 서버와 v2 데이터다. 모든 컨테이너를 지웠다가 다시 올려 휘발 상태 소실과 수동 복구를 연습한다. **호스트를 실제로 재부팅하는 실험은 아니다.** 이 Compose에는 서비스 `restart:` 정책이 없으며 OS 시작 순서나 Docker 자동 기동은 시험하지 않았다. 실제 호스트 재부팅에서 기존 컨테이너가 다시 시작된다면 writable layer의 CLI 로그인 파일은 남을 수 있어, 컨테이너를 새로 만드는 이 절과 조건이 다르다.

호스트 PowerShell의 `10-single-server`에서 실행한다. `down`에 `-v`를 붙이지 않으므로 디스크 볼륨은 남지만, 모든 사용자의 마운트가 끊기는 tmpfs 내용까지 보존되지는 않는다.

```powershell
docker compose --profile app down
docker compose up -d
docker compose exec ops ls -la /agent/auth
docker compose exec ops bao status
```

기존 모의 실험에서 `/agent/auth`는 비어 있었고 OpenBao는 `Initialized true`, `Sealed true`였다. 초기화 상태와 데이터는 남았고 해제 상태가 사라진 것이다. 무엇이 어디에 있었는지 나눠 보면 다음과 같다.

| 상태·자료 | 이번 down/up 뒤 | 다시 해야 하는 일 |
| --- | --- | --- |
| Raft의 KV v2 값·AppRole 설정 | 디스크 볼륨에 남음 | `init`, `setup.sh`를 반복하지 않음 |
| 서버의 해제된 메모리 상태 | 사라짐 | 이 장의 해제 키 2개 입력 |
| 공유 tmpfs의 role-id·래핑 토큰·`db.json` | 사라짐 | 새 인증 자료 공급 후 Agent 실행 |
| `ops`의 `~/.vault-token` 로그인 파일 | 컨테이너 재생성으로 사라짐 | 보관한 root 토큰으로 다시 로그인 |
| 서버 저장소의 토큰 기록 | down만으로 일괄 회수되지 않음 | 각 토큰의 만료·회수 여부와 별도로 판단 |
| 감사 로그 | 별도 디스크 볼륨에 남음 | 과거 기록과 이번 기동 기록을 구별 |

클라이언트의 토큰 파일이 사라졌다는 말은 서버에서 그 토큰을 폐기했다는 뜻이 아니다. 그래서 보관한 초기 root 토큰 문자열로 다시 로그인할 수 있다. 일반적인 재부팅에서도 tmpfs는 휘발하지만, swap이나 메모리 덤프의 잔존 여부는 별도 호스트 설정 문제이며 이번에 확인하지 않았다.

순서를 건너뛰고 바로 앱을 띄워 **준비 실패가 앱 시작을 막는 경로**를 본다. 다음 `up`은 실패가 정상이다.

```powershell
docker compose --profile app up -d
docker compose --profile app ps -a
docker compose --profile app logs agent
```

```text
service "agent" didn't complete successfully: exit 1
agent: runtime error encountered: error="no known role ID" exitCode=1
```

이 시작 경로에서는 role-id가 없어 Agent가 실패하고 의존 조건 때문에 `app`이 `Created` 상태에서 시작하지 않았다. 앱 자체도 파일의 존재와 크기를 검사하지만, 이것이 낡은 파일이나 잘못된 JSON까지 모두 걸러 낸다는 뜻은 아니다. 이제 저장소를 다시 초기화하지 않고 2절의 준비 순서로 복구한다. 호스트에서 `ops` 셸을 연다.

```powershell
docker compose exec ops sh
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
bao login
```

이 장에서 받은 root 토큰을 입력한다. 로그인이 끝나 셸 프롬프트가 돌아온 뒤 다음 블록을 실행한다.

해제 키에는 이 장에서 받은 서로 다른 2개를 넣고, `login`에는 이 장의 초기 root 토큰을 넣는다. `ops`가 새 컨테이너가 되어 CLI 로그인 파일이 없으므로 로그인이 필요하다. 해제와 로그인을 마친 뒤 인증 자료를 공급한다.

```sh
sh /ops/issue-credentials.sh
```

`exit`로 셸을 나온 뒤 래핑 토큰 발급 시점부터 5분 안에 Agent가 소비하도록 앱 기동을 진행한다.

```powershell
docker compose --profile app up -d
docker compose --profile app ps -a
docker compose --profile app logs agent
docker compose --profile app logs app
```

Agent의 회수 성공 로그와 최종 `Exited (0)`, 앱의 `Up`을 확인한다. 앱은 모의 중단 전에 마지막으로 저장한 `version=2`를 새 파일에서 읽는다. 이 버전은 Raft에 남아 있던 값에서 다시 만든 것이다. 실제 서버로 옮길 때는 이 수동 순서에 더해 OS·Docker 자동 기동, 해제 키 공급, 관리자 인증, 앱의 실제 연결을 따로 시험해야 한다.

## 9. 감사 로그로 확인하기

호스트 PowerShell의 `10-single-server`에서 두 검색을 따로 실행한다. 첫 명령과 둘째 명령의 출력·실패를 각각 읽는다.

```powershell
docker compose exec bao grep -c auth/approle/login /openbao/logs/audit.log
docker compose exec bao grep -c not-a-real-secret /openbao/logs/audit.log
```

첫 숫자는 AppRole 로그인 경로를 포함한 줄 수다. 요청·응답이 각각 기록될 수 있으므로 로그인 횟수와 같지 않다. 둘째 숫자는 기존 실습에서 `0`이었다. `grep -c`의 0은 이 예제 문자열을 찾지 못했다는 뜻이며, 일치가 없을 때의 종료 코드 1도 이 검색에서는 기대 결과다. 파일 접근 오류와는 구별한다.

행 수만으로 로그인 주체·조회 성공·회수 성공을 모두 판단할 수는 없다. 실제 기록을 따라가려면 서버 셸에서 관련 경로를 좁혀 본다. 로그 전체를 외부에 붙여 넣지 않고 필요한 필드를 읽는다.

```powershell
docker compose exec bao sh
```

```sh
grep -E 'auth/approle/login|secret/data/app/db|auth/token/revoke-self' /openbao/logs/audit.log
```

`-E`는 `|`로 구분한 여러 경로 중 하나가 포함된 줄을 고른다. 로그인, KV 조회, 자기 토큰 회수 각각의 요청·응답은 같은 `request.id`로 연결한다. 서로 다른 API 호출끼리는 ID가 다르므로 시각, 인증 정보와 HMAC 처리된 토큰 식별 정보도 함께 비교한다. 오류가 있는 응답과 성공 응답을 구별하고, HMAC 때문에 원문 토큰이 바로 보이지 않는다는 점도 기억한다. 특정 문자열 비교가 필요하면 [09장 감사 로그 실습](../09-operations/README.md#3-감사-로그)을 따른다.

감사 제외 경로와 민감 필드 처리의 예외도 09장과 같다. 평문 검색 0건이 모든 로그 필드의 비밀 유출 부재를 증명하지는 않는다. 살펴본 뒤 `exit`로 셸을 나온다.

## 10. 정리

호스트 PowerShell의 `10-single-server` 폴더에서 실행한다. 이 장의 컨테이너뿐 아니라 KV 값·토큰 기록·감사 로그를 가진 디스크 볼륨까지 삭제해도 되는지 확인한다.

```powershell
docker compose --profile app down -v
cd ..
```

`--profile app`은 앱과 Agent도 정리 대상에 포함하고 `-v`는 이름 있는 볼륨까지 지운다. `run --rm agent`로 만든 일회성 컨테이너는 정상 종료 뒤 자체 제거되지만, 실패·중단 후 잔여 자원이 없는지는 [00장의 정리 방법](../00-setup/README.md#5-정리-방법)으로 `openbao-study-10` 범위에서 확인한다. 보관할 백업이 없다면 이 장의 root 토큰과 해제 키 메모도 정리한다.

## 11. 실제 서버로 옮길 때 생각할 질문

직접 운영 방식을 생각한 뒤 해설과 비교한다. 설계 질문에는 하나의 정답이 없지만, 현재 실습이 보장하는 범위는 구분해야 한다.

1. 재부팅할 때마다 해제 키를 누가 넣는가? 08장의 자동 해제로 바꾸면 그 키는 어디에서 공급되는가?

<details><summary>해설</summary>

현재는 보관자가 Shamir 조각 2개를 넣는다. static seal로 바꾸면 서버 시작 전에 올바른 외부 AES 키 파일을 공급하는 경로가 필요하다. 같은 서버의 아직 열리지 않은 저장소 안에 유일한 사본을 두어서는 시작할 수 없다. 키 보관·공급·장애 복구 담당자를 정하고 실제 OS 재부팅으로 시험해야 한다.

</details>

2. role-id와 secret-id 공급은 사람이 하는가, 별도 장치가 하는가? secret-id의 수명과 사용 횟수는 그 방식에 맞는가?

<details><summary>해설</summary>

현재는 root로 로그인한 운영자가 스크립트를 실행한다. 래핑 토큰은 발급 시점부터 5분, 실제 secret-id는 발급부터 10분·로그인 1회이며 각각 다른 제한이다. 자동화할 때는 누가 발급 권한을 갖는지와 공급 지연·실패 뒤 재발급을 정한다. 파일 두 개를 동시에 교체하는 보장은 없으므로 병렬 공급도 그대로 도입하지 않는다.

</details>

3. 비밀 파일이 있다는 사실과 그 파일이 이번 기동에서 새로 만들어졌다는 사실을 어떻게 구분하는가?

<details><summary>해설</summary>

현재 스크립트는 비어 있지 않은 파일인지 검사하며, 그 검사만으로 최신성을 증명하지 못한다. 이번 실행의 인증·렌더링 로그와 기대 KV 버전, 앱의 가장 최근 기동 로그를 함께 비교한다. 운영에서는 기동별 식별자나 기대 버전을 확인하는 방식 등을 추가로 설계할 수 있지만 현재 설정에 구현된 검증은 아니다. 토큰 회수 실패 전에 파일이 이미 바뀌었을 가능성도 구분한다.

</details>

4. 이 실습의 root 토큰과 `ops` 셸의 권한을 운영에서는 어떤 관리자 정책과 로그인으로 바꿀 것인가?

<details><summary>해설</summary>

09장처럼 별도 관리자 로그인을 먼저 준비하고 실제 관리 작업이 되는지 확인한 뒤 초기 root 토큰을 폐기한다. 초기 설정·해제 키 보관·AppRole 발급의 담당 권한을 나누고 필요한 경로만 허용한다. 09장의 모든 경로 허용 정책도 실습용이므로 그대로 최소 권한 정책으로 부르지 않는다. 이 장에는 그 관리자 인증 경로를 아직 통합하지 않았다.

</details>

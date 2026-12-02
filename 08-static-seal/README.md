# 08. static seal로 자동 해제하기

02장의 Shamir 방식은 서버가 시작할 때마다 사람이 해제 키를 넣어야 한다. 자동 해제(auto-unseal)는 해제에 필요한 키를 사람 대신 외부 장치나 서비스가 공급한다. OpenBao의 static seal은 그중 가장 단순한 형태로, 설정 파일이 가리키는 AES-256 키로 root key를 감싸 둔다. 이 장에서는 static seal로 초기화하고, 재시작 뒤 자동 해제, 틀린 키와 키 분실, 키 교체를 차례로 시험한다.

목표는 **자동 해제에도 외부 키가 필요하다는 사실과, 복구 키가 그 키를 대신하지 못한다는 점**을 이해하는 것이다. 02장의 키 계층·봉인 상태·초기화를 알고 시작한다. 이 장은 별도 Compose 프로젝트와 빈 저장소를 쓰며, 02장의 Shamir 저장소를 static seal로 옮기는 마이그레이션 실습은 아니다.

저장소 루트의 PowerShell에서 시작한다. `powershell` 블록은 호스트에서, `sh` 블록은 3절에서 들어갈 bao 컨테이너 안에서 실행한다. 4절부터는 그 셸을 나와 다시 호스트에서 진행한다. 6~8절의 손상·삭제 실험은 앞 절에서 저장한 가짜 값과 원본 키 사본을 사용하므로 순서대로 수행한다.

## 1. 알아 둘 개념

static seal을 쓰면 키 계층의 맨 위가 바뀐다.

02장에서는 사람이 해제 키 조각을 모아 root key를 풀었다. 여기서는 `static 키 → root key → keyring의 데이터 키 → 저장 데이터` 순서로 푼다. 바뀌는 부분은 root key를 감싸는 맨 위 키의 공급 방식이다.

| | Shamir(02장) | static seal(이 장) |
| --- | --- | --- |
| root key를 감싸는 키 | 해제 키 조각을 합쳐 만든 키 | 설정에 지정한 32바이트 키 |
| 시작할 때 | 사람이 조각을 넣어야 해제된다 | 키 파일을 읽어 자동으로 해제된다 |
| 초기화 때 받는 조각 | 해제 키(unseal key) | 복구 키(recovery key) |

이름이 비슷한 세 자료를 구별한다. **static 키**는 파일에서 읽어 root key를 푸는 실제 암호화 키다. **복구 키**는 수동 봉인 뒤 다시 열기, root 토큰 재발급 같은 중요 작업을 승인하는 조각이다. **root 토큰**은 API 관리자 인증 수단이다. root key라는 내부 암호화 키와 root 토큰도 서로 다르다.

복구 키만으로 root key를 풀 수는 없다. 복구 키 조각을 모아 다시 열도록 승인해도 실제 해제에는 올바른 static 키가 필요하다. 2.7.2의 CLI로 root 토큰을 재발급하려면 조각과 함께 권한 있는 토큰도 필요하다([09장 8절](../09-operations/README.md#8-root-토큰이-다시-필요할-때)). static 키 사본을 모두 잃으면 복구 키가 있어도 저장소를 열 수 없다. 6절에서 틀린 키로 그 차이를 확인한다.

static seal의 보호 효과는 키의 보관·공급 경로에 크게 좌우된다. 데이터와 같은 디스크에 키 파일을 두면 디스크를 가져간 사람이 둘 다 얻을 수 있다. 이 실습은 동작을 보기 위해 키를 Docker 디스크 볼륨 `seal-key`에 둔다. 외부 키 공급자나 메모리 주입 도구를 구현한 예제는 아니다. 운영에서는 신뢰할 수 있는 별도 공급 경로와 재시작 때의 재공급 절차를 정해야 한다.

확인 근거: [static seal 설정 문서](https://openbao.org/docs/configuration/seal/static/)

![static 키는 저장소 복호화에 필요하고 복구 키 조각은 중요 작업을 승인하므로 둘이 서로 대체되지 않는 역할 비교](../assets/diagrams/ch08-key-roles.png)

복구 키를 모았다는 사실과 저장소를 풀 static 키가 있다는 사실을 나눠 읽는다. 키 파일이 없거나 틀리면 승인 조각만으로 저장소를 열 수 없다. 이 장의 키 계층을 설명하는 개념도다. [그림을 크게 읽는 HTML](../assets/diagrams/ch08-key-roles.html)

## 2. 키 만들기

먼저 [keytool.sh](keytool.sh)가 만들 키의 형식을 알아 둔다. AES-256 키의 256비트는 32바이트이며, 여기서는 `/dev/urandom`에서 읽은 난수 32바이트를 그대로 파일에 쓴다. 32글자짜리 비밀번호를 정하는 작업이 아니다. 같은 바이트를 hex 문자로 표시하면 64자가 되고 base64는 또 다른 표시 방식이다.

**잠깐: `new`는 기존 같은 이름의 키를 덮어쓴다.** 아래 명령은 빈 실습 볼륨에서 처음 한 번만 실행한다. 스크립트가 기존 파일을 거절하지 않고 `head -c 32 /dev/urandom > 파일`로 다른 난수를 쓴다. 이미 초기화한 서버에서 ‘다시 시작’하려고 재실행하면 원본 키를 잃을 수 있다. 키 파일을 잃었다면 `new`로 대체하지 말고 원본 사본을 복원해야 한다.

```powershell
cd 08-static-seal
docker compose run --rm keytool new lab-key-1
```

`keytool`은 Compose에 정의한 도구 서비스다. `run`은 새 일회성 컨테이너를 만들고, `--rm`은 종료 후 그 컨테이너만 지운다. 키는 이름 있는 `seal-key` 볼륨에 남는다. 서비스 이름 뒤 `new lab-key-1`은 Docker 옵션이 아니라 스크립트에 전달할 동작과 파일 이름이다. `profiles: ["tools"]`라 평소 `up`에서 빠지지만 이름을 지정한 `run`으로 실행할 수 있다.

```text
-r--------    1 openbao  openbao         32 ... lab-key-1
```

출력에서 파일 이름 `lab-key-1`, 크기 `32`, 권한 `-r--------`을 읽는다. 도구는 root 사용자 `0:0`으로 파일 생성·소유권 변경을 수행한 뒤 `chown 100:1000`, `chmod 0400`으로 서버 UID 100만 읽게 한다. 권한이 읽기 전용이어도 이 root 도구의 덮어쓰기 방지는 되지 않으므로 `new` 재실행 경고를 지켜야 한다.

[server.hcl](server.hcl)의 `seal "static"` 블록은 `current_key_id="lab-key-1"`과 `current_key="file:///openbao/seal/lab-key-1"`을 지정한다. 앞은 키 내용의 식별자, 뒤는 키를 읽을 파일 위치다. ID는 파일명과 같게 정했을 뿐 두 설정의 역할이 같은 것은 아니다. `file://` 뒤에 절대 경로가 이어져 슬래시가 세 개다. 키 내용이 바뀌면 식별자도 그 내용에 대응하게 관리해야 한다.

서버 서비스에는 `seal-key`를 `:ro`로 연결해 읽기만 허용하지만 도구 서비스는 같은 볼륨을 수정할 수 있다. Raft 데이터는 다른 볼륨 `bao-data`에 저장한다. 단, 두 볼륨이 같은 Docker 호스트 디스크에 있다면 물리적으로 키와 데이터를 분리 보관한 것은 아니다.

기존 OpenBao 2.7.2 실습에서는 32바이트 원시값과 줄바꿈 없는 64자 hex를 받아들였고, `base64` 명령으로 만든 값처럼 끝에 줄바꿈이 붙은 base64는 `unknown encoding for AES-256 key` 오류로 시작하지 않았다. 이것을 base64 전체가 지원되지 않는다는 뜻으로 확대하지 않는다. [공식 설정 문서](https://openbao.org/docs/configuration/seal/static/)는 base64·hex 표현도 설명하지만 이 장은 원시값 방식으로 진행한다. 줄바꿈 유무별 입력 조합을 모두 검증한 예제는 아니다.

## 3. 초기화하면 바로 해제된다

키 파일 생성이 성공하면 2절에서 사용한 호스트 PowerShell의 `08-static-seal` 폴더에서 계속한다. 기본 구성은 컨테이너 안에서 HTTP로 접속한다. 운영에서 네트워크로 제공할 API의 TLS 원칙은 06장을 따른다.

**웹도 사용할 때만** 첫 `docker compose up` 전에 다음 두 줄을 실행한다. 공용 파일이 `BAO_UI=true`를 설정하고 호스트의 `127.0.0.1:18208`을 컨테이너의 8200 포트에 연결한다. 이후 Compose 명령과 정리까지 같은 PowerShell을 쓴다. 이미 만든 `lab-key-1`은 그대로 사용한다.

```powershell
$env:OPENBAO_STUDY_UI_PORT = '18208'
$env:COMPOSE_FILE = 'compose.yaml;../compose.web-server.yaml'
```

CLI만 쓸 때도 다음 시작 명령은 같다.

```powershell
docker compose up -d
docker compose exec bao sh
```

`exec bao sh`는 실행 중인 bao에 셸을 연다. `BAO_ADDR`은 컨테이너 내부의 `http://127.0.0.1:8200`을 가리킨다. 이어지는 명령은 이 셸 안에서 실행한다.

```sh
bao status
```

```text
Seal Type                static
Recovery Seal Type       shamir
Initialized              false
Sealed                   true
```

`Seal Type static`은 실제 자동 해제 방식이고 `Recovery Seal Type shamir`는 복구 승인 조각을 나누는 방식이다. 두 줄이 함께 나와도 모순이 아니다. 아직 저장소를 초기화하지 않았으므로 `Initialized false`, `Sealed true`다. 봉인 상태를 알려 준 `bao status`의 종료 코드 2도 이 단계에서는 정상이다.

static seal은 초기화에서 복구 키를 만든다. `Initialized false`일 때 셸이나 웹 한 곳에서만 초기화한다. 이미 초기화한 볼륨이면 이 저장소의 복구 키·토큰을 사용해 상태 확인부터 이어간다.

**웹에서 초기화하려면** [08장 웹 UI](http://127.0.0.1:18208/ui/)에서 **Create a new Raft cluster → Next**를 선택한다. **Key shares**에 `3`, **Key threshold**에 `2`를 넣고 **Initialize**를 누른다. static seal에서 이 두 필드는 복구 키의 조각 수와 정족수다. 결과의 **Key 1~3**을 복구 키로 표시해 **Initial root token**과 따로 보관한다. 자동 해제가 끝나면 **Continue to Authenticate**로 이동해 **Token**으로 로그인한다. 아래 `operator init`을 건너뛰고 셸에서 `bao status`를 실행한다. [OpenBao 2.7.2 초기화 요청의 복구 키 처리](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/controllers/vault/cluster/init.js)

<details>
<summary>Raft 선택과 복구 키 입력 화면</summary>

단일 노드에서 새 Raft 클러스터를 고르고 입력란에 `3`과 `2`를 넣는다. static seal 구성에서 이 숫자는 수동 복구에 쓸 키의 조각 수와 정족수다.

![static seal 서버에서 새 Raft 클러스터 선택](../assets/screenshots/08-raft-choice.png)

![복구 키 조각 3개와 정족수 2개를 지정한 초기화 양식](../assets/screenshots/08-recovery-init.png)

</details>

초기화 결과 아래에서 **Continue to Authenticate**를 찾는다. 서버가 static 키 파일로 자동 해제되어 곧바로 로그인할 수 있다.

![초기화 결과의 복구 키와 Continue to Authenticate 버튼](../assets/screenshots/08-recovery-result.png)

**셸에서 초기화하려면** 다음 명령을 쓴다. `-recovery-shares=3`은 조각 총수, `-recovery-threshold=2`는 중요 작업 승인에 필요한 서로 다른 조각 수다.

```sh
bao operator init -recovery-shares=3 -recovery-threshold=2
```

출력의 복구 키 3개와 `Initial Root Token`을 이 장의 실습용 메모에 보관한다. 복구 키는 5~6절에서 입력하므로 조각 번호도 구별해 둔다. 이제 상태를 조회한다.

```sh
bao status
```

해제 키를 입력하지 않았는데도 `Initialized true`, `Sealed false`가 된다. 서버가 설정의 static 키 파일로 해제한 것이다. 막 기동해 아직 전이 중이면 잠시 뒤 상태를 다시 보고, Raft의 `HA Mode active`까지 확인한 뒤 다음 요청을 보낸다. 계속 봉인돼 있거나 프로세스가 종료됐다면 호스트의 서버 로그에서 키 파일 경로·형식·권한을 확인한다.

셸에서 `bao login`을 실행하고 이 장의 `Initial Root Token`을 입력한다. 웹과 CLI는 로그인 정보를 따로 보관하므로 웹으로 초기화하고 로그인한 경우에도 필요하다.

```sh
bao login
```

그다음 서버 모드에 없는 `secret/` KV v2 엔진을 `-path=secret`으로 등록하고 가짜 값을 저장한다.

<details>
<summary>웹에서 재시작 후 읽어 볼 값 준비하기</summary>

**Secrets Engines → Enable new engine → KV → Next**에서 경로를 `secret`으로 정하고 **Enable Engine**을 누른다. 이미 목록에 있으면 그 엔진을 연다. **Create secret**에서 `app/db`에 `password=not-a-real-secret-v1`을 한 번 저장한다. 웹에서 마쳤다면 아래 셸의 등록·저장 두 줄을 건너뛴다.

![서버에 secret 경로의 KV 엔진을 등록하는 양식](../assets/screenshots/02-engine-path.png)

</details>

```sh
bao secrets enable -path=secret kv-v2
bao kv put secret/app/db password=not-a-real-secret-v1
```

## 4. 재시작해도 자동으로 해제된다

`exit`로 bao 셸을 나와 호스트 PowerShell에서 재시작한다. `restart`는 기존 컨테이너를 다시 시작한다. 설정 파일 연결을 바꿔 새 컨테이너를 만드는 9절의 재생성과 다르다.

```powershell
docker compose restart bao
docker compose exec bao bao status
```

`exec bao bao status`의 첫 bao는 서비스 이름, 두 번째 bao는 그 안에서 실행할 CLI다. `Sealed false`를 확인한 뒤 값을 읽는다. 막 시작한 순간에는 자동 해제·리더 선출이 진행 중일 수 있으므로 상태와 로그를 보고 판단한다. 키 오류가 계속되면 해제 키를 무작정 입력하지 말고 6~7절에서 비교할 증상을 확인한다.

```powershell
docker compose exec bao bao kv get -field=password secret/app/db
```

`-field=password`는 값 하나만 출력한다. `not-a-real-secret-v1`이면 저장소 값도 유지됐다. 02장과 달리 아무도 해제 키를 넣지 않았다. 로그인 정보는 같은 컨테이너의 `~/.vault-token`에 남아 조회에 쓰였다. 자동 해제 성공이 로그인까지 자동 수행했다는 뜻은 아니다.

웹에서도 같은 주소를 다시 연다. 로그인 화면이 나오면 **Token**으로 이 장의 초기 root 토큰을 입력한다. **Secrets Engines → secret/ → app/ → db**에서 버전 1의 `password`를 펼쳐 셸에서 읽은 값과 비교한다. 복구 키 입력 없이 기존 값을 읽었으면 다음 절의 수동 봉인으로 넘어간다.

재시작 뒤 **Version 1**을 읽을 수 있다. 여기서 관찰할 점은 로그인 전에 복구 키 조각을 입력할 필요가 있었는지다.

![재시작 후 자동 해제된 static seal 서버에서 읽은 KV 버전 1](../assets/screenshots/08-auto-open.png)

## 5. 수동 봉인과 복구 키

이번에는 정상 해제된 서버를 사람이 명시적으로 봉인한다. 재시작 뒤 자동 해제와 같은 상황으로 보지 않는다. 같은 프로세스에서 수동 봉인한 뒤 복구 키로 다시 열도록 승인하는 실험이다.

```powershell
docker compose exec bao bao operator seal
```

봉인 뒤 웹 UI를 다시 열면 **Unseal OpenBao** 화면에서 조각을 입력할 수 있다. 웹을 쓴다면 **복구 키** 두 조각을 한 번에 하나씩 **Unseal**로 제출한 뒤 셸에서 `docker compose exec bao bao status`로 `Sealed false`를 확인한다. 이 경우 아래 두 해제 명령은 건너뛴다. static 키 파일은 서버가 직접 읽으므로 그 내용을 브라우저에 붙여 넣을 일이 없다.

첫 복구 키를 제출한 시점이다. 서로 다른 두 번째 조각을 제출하면 로그인 화면으로 넘어간다.

![수동 봉인 뒤 첫 복구 키 제출 시 표시된 진행률 1/2](../assets/screenshots/08-recovery-unseal.png)

셸로 진행한다면 다음 unseal 명령이 입력을 요청할 때 복구 키 조각 하나를 넣는다. 두 번째 명령에는 다른 복구 키 조각을 넣는다. 정족수는 3개 중 2개다.

```powershell
docker compose exec bao bao operator unseal
```

입력을 요청하면 이 절에서 지정한 복구 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```powershell
docker compose exec bao bao operator unseal
```

입력을 요청하면 이 절에서 지정한 복구 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

이 실습에서는 수동으로 봉인한 뒤 저절로 다시 열리지 않았고, 서로 다른 복구 키 두 개를 넣어 `Unseal Progress 1/2`를 거쳐 `Sealed false`가 됐다. 이때도 root key를 실제로 푸는 것은 static 키다. 복구 키는 다시 열어도 된다는 승인 역할을 한다. 수동 봉인 한 번으로 이후 재시작의 자동 해제 기능까지 영구히 꺼진다는 뜻은 아니다.

## 6. 키가 틀리면 복구 키로도 열리지 않는다

정상 키로 해제된 상태에서 원래 키를 백업하고, 같은 이름의 파일을 다른 난수로 덮어쓴 뒤 재시작한다. 이 백업은 같은 `seal-key` 볼륨 안의 `lab-key-1.backup` 사본이다. 실험을 되돌리기 위한 사본이며 디스크 장애 대비 외부 백업은 아니다.

여기서부터 키 파일의 백업·변경·복원은 호스트 PowerShell의 `keytool`로 진행한다. 웹에서 봉인 화면이 보이거나 접속이 끊겼을 때는 아래의 `status`, `ps -a`, 서버 로그로 원인을 구별한다.

**먼저 정상 키의 백업을 만든 뒤에만 손상 명령을 실행한다.** 손상시킨 뒤 `backup`을 다시 실행하면 백업도 잘못된 키로 덮어쓸 수 있다.

```powershell
docker compose run --rm keytool backup lab-key-1
```

도구의 `cp`가 원본을 `.backup`으로 복사한다. 명령이 성공하고 출력에 원본과 사본이 둘 다 있는지 확인한 다음 손상시킨다. `corrupt`는 같은 파일명에 다른 난수를 덮어쓰는 의도적 장애 동작이다.

```powershell
docker compose run --rm keytool corrupt lab-key-1
docker compose restart bao
docker compose exec bao bao status
```

서버 상태와 함께 최근 로그를 본다. `--tail 1`은 마지막 한 줄만 고르므로 아래 경고가 그 한 줄에 없으면 `docker compose logs --tail 20 bao`로 주변 로그를 확인한다. 마지막 줄이 다른 내용이라는 이유만으로 장애가 없다고 판단하지 않는다.

```powershell
docker compose logs --tail 1 bao
```

서버 프로세스는 떠 있지만 `Sealed true`이고, 로그에 아래 경고가 몇 초마다 남는다.

```text
failed to unseal core: error="fetching stored unseal keys failed: invalid key: failed to decrypt keys from storage: failed to open ciphertext: cipher: message authentication failed"
```

읽을 부분은 `failed to unseal core`와 `cipher: message authentication failed`다. 파일은 있어 설정을 읽고 프로세스는 시작했지만 그 키로 저장 정보를 풀 수 없는 상태다. 이번에는 원인을 알고 다른 난수로 바꾼 실험이며 실제 장애에서 이 메시지만으로 모든 원인을 단정하지 않는다.

초기화 때 받은 서로 다른 복구 키 두 개로 열기를 승인해 본다. 이것도 실패가 기대되는 실험이다.

```powershell
docker compose exec bao bao operator unseal
```

입력을 요청하면 이 절에서 지정한 복구 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```powershell
docker compose exec bao bao operator unseal
```

입력을 요청하면 이 절에서 지정한 복구 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

두 번째 입력에서 아래 오류가 난다. 복구 키를 검증하는 정보도 static 키로 암호화되어 있어 올바른 static 키가 없으면 승인 절차만으로 해결할 수 없기 때문이다. 새 복구 키나 새 난수 파일을 만드는 것으로 기존 데이터를 복구할 수는 없다.

```text
* invalid key: failed to verify recovery key: failed to decrypt encrypted stored keys: failed to open ciphertext: cipher: message authentication failed
```

## 7. 키 파일이 없으면 서버가 시작하지 않는다

이제 잘못된 내용의 현재 파일마저 없애 본다. 앞 절의 `.backup`은 지우지 않고 남겨 둔다. `remove`는 지정한 파일만 `rm -f`로 제거하는 도구 동작이다.

```powershell
docker compose run --rm keytool remove lab-key-1
docker compose restart bao
docker compose ps -a bao
docker compose logs --tail 1 bao
```

`ps -a`는 종료된 컨테이너도 표시한다. 이번에는 `Exited (1)`로 멈추는 결과를 읽는다. 서버가 실행 중이지 않으므로 `exec`로 안에 들어가려 하지 말고 로그에서 시작 실패 원인을 본다.

```text
Error configuring seal "static": error reading file at file:///openbao/seal/lab-key-1: open /openbao/seal/lab-key-1: no such file or directory
```

끝의 `no such file or directory`는 이번에는 파일 부재가 원인임을 보여 준다. `error reading file`이라는 앞부분만으로 모든 읽기 오류를 부재라고 판단하지 않는다. 권한·마운트 경로가 잘못돼도 읽지 못할 수 있다.

틀린 키 실험은 프로세스가 떠 있지만 봉인 상태이고, 파일 없음 실험은 설정 오류로 시작에 실패했다. API가 응답하지 않으면 `ps -a`와 로그로 먼저 둘을 구별한다.

## 8. 원래 키로 되돌리기

`restore`는 남겨 둔 `lab-key-1.backup`을 원래 파일명으로 복사한다. 새 키를 만드는 `new`와 다르다. 직전 서버 컨테이너는 이미 만들어져 있고 멈춘 상태이므로 `start`로 시작한다.

```powershell
docker compose run --rm keytool restore lab-key-1
docker compose start bao
docker compose exec bao bao status
```

자동 해제가 완료돼 `Sealed false`인지 확인한 다음 저장했던 값을 읽는다. 전이 중이면 잠시 뒤 상태를 다시 조회하고 계속 봉인되면 복원 파일·로그부터 확인한다.

```powershell
docker compose exec bao bao kv get -field=password secret/app/db
```

`not-a-real-secret-v1`이 나오면 키 파일 내용만 바꿨던 이 실험에서 데이터를 다시 읽은 것이다. 데이터를 새로 만든 것이 아니다. 원래 키 사본이 하나도 없었다면 이 저장소는 복구 키만으로 다시 열 수 없다. 아직 9절의 키 교체는 하지 않은 상태다.

## 9. 키 교체

![key1만 쓰는 이전 상태에서 key2와 key1을 함께 공급해 다시 감싼 뒤 key2만 쓰는 최종 상태로 바뀌는 키 교체 과정](../assets/diagrams/ch08-rotation.png)

그림의 단계는 아래 세 HCL 설정을 읽는 지도다. 새 키로 다시 감싼 뒤에는 이전 키만 제공하는 설정으로 열리지 않는다. 키 교체는 저장한 가짜 비밀번호를 v2로 바꾸는 작업과 다르다. [그림을 크게 읽는 HTML](../assets/diagrams/ch08-rotation.html)

여기서는 원래 키를 복원하고 v1 값을 다시 읽은 상태에서 진행한다. 틀린 키를 덮어쓰는 실험과 **정상적인 키 교체**는 다르다. 교체는 이전 키를 읽을 수 있는 상태에서 새 키로 다시 감싸는 절차다.

**교체는 CLI로 진행한다.** 아래 세 번의 `up`은 각각 `-f`로 파일을 지정하므로 PowerShell의 `COMPOSE_FILE`보다 명령줄의 목록이 우선한다. 첫 재생성부터 웹용 파일이 빠져 18208 포트가 닫힌다. 포트를 되살리려고 별도의 `docker compose up`을 실행하면 서버에 연결한 seal 설정도 바뀔 수 있다. 교체 중에도 웹이 필요하면 세 `up` 모두에서 해당 단계의 `-f` 목록 끝에 `-f ../compose.web-server.yaml`을 추가하고, 아래 순서대로 각 단계를 한 번씩만 실행한다.

새 키를 만들고 새·옛 키를 함께 지정한 [server-rotate.hcl](server-rotate.hcl)을 적용한다. `current_key_id`와 `current_key`에는 새 lab-key-2를, `previous_key_id`와 `previous_key`에는 기존 lab-key-1을 지정했다. ID와 파일 내용이 짝을 이뤄야 하며 ID만 새 이름으로 바꿔도 되는 것은 아니다.

**`new lab-key-2`도 같은 이름이 있으면 덮어쓴다.** 이 장을 다시 진행하는 중이라면 현재 저장소가 어느 키를 쓰는지 확인하기 전 이 명령부터 재실행하지 않는다. 처음 교체하는 빈 lab-key-2 위치에서 한 번만 만든다.

```powershell
docker compose run --rm keytool new lab-key-2
```

[compose.rotate.yaml](compose.rotate.yaml)은 서버에 연결할 HCL만 바꾸는 덮어쓰기 파일이다. `-f` 두 개는 앞의 기본 구성에 뒤 구성을 합친다. 같은 컨테이너 대상 경로에 연결할 HCL이 바뀌므로 bao 컨테이너는 재생성되지만 데이터·키 볼륨은 유지한다. CLI의 로그인 파일은 컨테이너 내부 파일이라 이때 사라진다.

```powershell
docker compose -f compose.yaml -f compose.rotate.yaml up -d bao
docker compose logs bao | Select-String "upgrading"
docker compose exec bao bao status
```

```text
core.autoseal: upgrading recovery key
core.autoseal: upgrading stored keys
```

PowerShell의 `Select-String`은 로그에서 `upgrading`이 포함된 줄을 고른다. 위 두 줄은 기존 실습에서 복구 키 관련 정보와 저장된 키를 새 키로 감싸는 단계에 남은 로그다. `Sealed false`도 확인한 뒤 다음 비교로 넘어간다. 시작 직후 아직 줄이 안 보이면 잠시 뒤 로그·상태를 다시 확인하며, 반복되는 해제 오류가 있으면 새·옛 키의 ID와 경로부터 대조한다.

서버는 이전 키로 저장된 정보를 풀어 새 키로 다시 감쌌다. 이제 이전 키만 둔 원래 설정으로 돌아가면 열리지 않는지 비교한다. 다음 `up`은 기본 compose.yaml만 쓰므로 다시 lab-key-1만 지정한 설정으로 재생성한다. 의도적인 실패 실험이며 데이터 볼륨을 지우는 단계가 아니다.

```powershell
docker compose -f compose.yaml up -d bao
docker compose exec bao bao status
docker compose logs --tail 1 bao
```

```text
failed to unseal core: error="fetching stored unseal keys failed: failed to decrypt keys from storage: unknown key id for data: `lab-key-2`"
```

`unknown key id for data: lab-key-2`는 데이터가 이제 새 키 ID를 가리키는데 현재 설정은 그 키를 제공하지 않는다는 단서다. 여기서 옛 `.backup`을 복원하는 것으로 교체가 취소되는 것은 아니다. 새 키만 둔 [server-key2.hcl](server-key2.hcl)로 다시 띄운다.

```powershell
docker compose -f compose.yaml -f compose.key2.yaml up -d bao
docker compose exec bao bao status
```

`Sealed false`를 확인한다. 재생성으로 CLI 로그인 파일이 없어졌으므로 다음 login 입력에는 처음 초기화 때 보관한 root 토큰을 넣는다. 키를 교체했다고 root 토큰이 새로 발급된 것은 아니다.

```powershell
docker compose exec bao bao login
```

이 장에서 받은 root 토큰을 입력한다. 로그인이 끝나 셸 프롬프트가 돌아온 뒤 다음 블록을 실행한다.

```powershell
docker compose exec bao bao kv get -field=password secret/app/db
```

마지막 명령이 `not-a-real-secret-v1`을 출력하면 새 키만 제공하는 구성에서 기존 값을 읽은 것이다. 현재 적용 상태는 ‘lab-key-2만 지정’, 저장 값은 여전히 v1이다. 앞의 `restart`가 로그인 파일을 보존했던 것과 `up`에 의한 재생성이 파일을 없앤 차이도 함께 기억한다.

운영에서는 교체 확인 후 활성 설정의 `previous_key`를 제거하는 단계와 이전 키 사본을 최종 폐기하는 시점을 구별한다. 과거 백업을 복구하는 데 이전 키가 필요한지는 백업 보존 정책과 복원 시험으로 확인해야 한다. 이 자료에서는 키 교체 전 스냅샷을 다른 키 상태에서 복원하는 경우까지 시험하지 않았다. 따라서 현재 저장소가 열린다는 이유만으로 모든 옛 키 사본을 바로 없애도록 안내하지 않는다.

## 10. 운영에서 더 생각할 점

static 키는 데이터와 다른 보호 경계에 두고 신뢰할 수 있는 경로로 공급한다. 메모리 파일을 사용한다면 OpenBao 프로세스가 시작할 때 그 파일이 있어야 하며 재부팅·재기동 후 누가 다시 공급할지도 정해야 한다. 파일을 읽은 뒤 언제 없애도 되는지, 장애 시 재공급을 어떻게 할지는 이 예제로 검증한 내용이 아니다.

사용 가능한 데이터 사본과 그 데이터를 열 올바른 키가 모두 필요하다. 키 백업은 데이터 백업과 따로 보호하며, 데이터가 남아 있어도 해당 키 사본을 모두 잃으면 열 수 없다. 같은 볼륨 안 `.backup`은 잘못된 키 실험을 되돌릴 뿐 볼륨 전체 손실을 대비하지 못한다.

이 실습처럼 키 파일이 늘 디스크에 있으면 서버 시작 때 사람이 조각을 입력하지 않아도 되지만, 디스크를 얻은 사람이 데이터와 키를 함께 얻을 수 있다. 메모리로만 공급한다면 재부팅 때 파일이 사라져 별도 공급 주체가 다시 채워야 한다. 자동 해제는 키 공급 책임을 없애기보다 사람의 조각 입력에서 다른 공급 경로로 옮기는 선택이다. 외부 장치·서비스의 인증과 가용성도 그 경로에 포함한다.

## 11. 정리

서버를 띄운 PowerShell의 08장 폴더에서 실행한다. 교체에 사용한 Compose 파일도 같은 프로젝트와 볼륨을 가리키므로 아래 명령으로 정리할 수 있다. 웹 실습에서 설정한 두 환경 변수는 `down`이 끝난 뒤 지운다.

```powershell
docker compose down -v
Remove-Item Env:COMPOSE_FILE, Env:OPENBAO_STUDY_UI_PORT -ErrorAction SilentlyContinue
cd ..
```

`down -v`는 컨테이너·프로젝트 네트워크와 이름 있는 볼륨을 제거한다. `seal-key`의 새·옛 키와 `.backup`, `bao-data`의 저장소가 함께 지워진다. 이 장에서 받은 복구 키·root 토큰 메모도 실습 종료와 함께 정리한다. 이미지는 다음 장을 위해 남긴다.

## 12. 확인 질문

직접 답을 생각한 뒤 해설을 펼쳐 확인한다.

1. static seal에서 복구 키만 남고 static 키를 잃으면 어떻게 되는가?

<details>
<summary>해설</summary>

그 저장소를 여는 올바른 static 키 사본이 전혀 없다면 복구 키 조각만으로 열 수 없다. 복구 키는 중요 작업 승인용이며 root key를 실제로 푸는 static 키를 대신하지 않는다. 임의의 새 난수를 같은 파일명으로 만들어도 기존 암호문을 푸는 키가 되지 않는다. 원본 사본을 복원해야 한다.

</details>

2. "봉인 상태로 떠 있는 서버"와 "시작하지 못한 서버"는 각각 어떤 원인을 의심해야 하는가?

<details>
<summary>해설</summary>

이 장에서 파일 내용만 다른 난수로 바꾼 경우에는 프로세스는 시작했지만 해제 실패로 Sealed true가 유지됐다. 파일 자체를 제거한 경우에는 설정 중 읽기 오류로 Exited (1)이 됐다. 실제 장애에서는 ps와 로그 끝의 원인 문구를 함께 본다. 읽기 오류에는 파일 부재뿐 아니라 경로·권한 문제도 있으므로 에러 접두어 하나로 단정하지 않는다.

</details>

3. 키를 교체할 때 `previous_key`가 필요한 이유는?

<details>
<summary>해설</summary>

교체 전에는 저장된 키 정보가 이전 static 키로 감싸져 있다. 그 정보를 열 이전 키를 제공하고 새 current_key로 다시 감싸야 한다. ID와 키 내용은 서로 대응해야 한다. 교체 후 새 키만으로 현재 저장소가 열리는지 확인하고, 과거 백업 복구 조건까지 확인한 뒤 이전 키 사본의 폐기 시점을 정한다.

</details>

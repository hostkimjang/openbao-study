# 02. 서버 모드에서 초기화와 봉인 해제

01장의 dev 서버는 준비 과정을 자동으로 마쳤고 재시작하면 저장한 값도 사라졌다. 이번에는 디스크에 데이터를 보관하는 서버를 띄운다. 데이터가 남아 있어도 서버를 시작할 때마다 바로 읽을 수 있는 것은 아니다. 저장소를 여는 봉인 해제를 직접 해야 한다.

이 장에서는 초기화, 봉인 해제, 로그인의 차이를 익히고 3개 키 조각 중 2개로 서버를 연다. 재시작 뒤에는 봉인을 다시 풀어 이전 값을 읽어 본다. OpenBao 2.7.2와 단일 노드 Raft 저장소를 사용하며 [01장](../01-dev-server/README.md)의 KV 명령을 알고 있다고 가정한다. 다만 실습 서버와 데이터는 독립적이므로 01장의 root 토큰이나 저장 값을 가져오지 않는다.

## 1. 봉인과 해제가 필요한 이유

서버가 디스크에 비밀값을 보관한다면 디스크를 가져간 사람이 파일을 읽을 가능성도 생각해야 한다. OpenBao는 KV 값, 정책, 토큰 등 암호화 장벽 안에 저장하는 데이터를 암호화한다. 이때 데이터를 암호화하는 키도 안전하게 보관해야 하므로 키를 다른 키로 암호화해 둔다. 이를 키를 감싼다고 표현한다.

| 층 | 하는 일 | 저장 방식 |
| --- | --- | --- |
| 해제 키(조각을 합친 키) | root key를 암호화해 감싼다 | 이 Shamir 구성에서는 서버 저장소에 완성된 키를 보관하지 않고 사람이 조각을 보관한다 |
| root key | keyring을 감싼다 | 해제 키로 암호화해 저장소에 둔다 |
| keyring의 데이터 키 | KV 값, 정책, 토큰 같은 데이터를 암호화한다 | root key로 암호화해 저장소에 둔다 |

keyring은 데이터 암호화 키를 담은 묶음이다. 서버 프로세스가 처음 시작하면 저장소 위치는 알지만 이 키들을 풀어 비밀값을 읽을 수는 없다. 이 상태가 **봉인(sealed)**이다. 운영자가 필요한 해제 키 조각을 제출하면 서버가 root key와 keyring을 풀어 메모리에 올린다. 이 과정이 **봉인 해제(unseal)**다. 서버를 다시 시작하면 이 메모리 상태를 다시 준비해야 한다.

root key와 **root 토큰**은 이름이 비슷하지만 용도가 다르다. root key는 서버 내부에서 저장소의 키를 감싸는 암호화 키다. root 토큰은 API 요청을 보낼 때 관리자 권한을 증명하는 자격증명이다. root 토큰을 입력한다고 봉인이 풀리지 않으며, 해제 키 조각을 로그인 토큰으로 쓰지도 않는다.

![해제 키가 root key를, root key가 데이터 키 묶음을 감싸며 root 토큰은 API 인증에 따로 쓰이는 키 계층](../assets/diagrams/ch02-key-hierarchy.png)

위에서 아래로 키를 풀어 저장 데이터를 읽는다. root 토큰은 이 복호화 사슬 바깥의 API 자격증명이다. 이 그림은 본문의 키 계층을 설명하는 개념도이며 실행 화면이 아니다. [그림을 크게 읽는 HTML](../assets/diagrams/ch02-key-hierarchy.html)

이번 장의 세 작업은 다음 순서다.

1. **초기화(init)**: 비어 있는 저장소에 키 체계를 만들고 첫 root 토큰을 발급한다. 저장소마다 처음 한 번 한다.
2. **봉인 해제(unseal)**: 저장소를 복호화해 서비스할 수 있도록 키를 준비한다. 이 구성에서는 서버가 시작할 때마다 한다.
3. **로그인(login)**: CLI가 이후 요청에 사용할 토큰을 저장한다. 봉인이 풀린 뒤 그 토큰의 권한으로 작업한다.

Shamir 방식은 해제 키를 N개 조각으로 나누고 그중 서로 다른 T개가 모여야 원래 키를 복원하는 방식이다. 이 장은 3개로 나누고 2개로 푼다. 어느 번호든 서로 다른 2개면 된다. 조각을 서로 다른 사람에게 맡길 때 한 사람이 혼자 서버를 열지 못하게 할 수 있다. 실습에서는 과정을 익히려고 한 사람이 세 조각을 모두 보관한다.

![세 조각 중 서로 다른 두 조각이 모여야 봉인을 풀 수 있고 어느 조합이든 가능하다는 Shamir 정족수 과정](../assets/diagrams/ch02-unseal.png)

조각 하나를 두 번 넣는 것으로 정족수를 채우지는 못한다. 그림의 조합은 이 장의 `-key-shares=3 -key-threshold=2`를 설명하며, 해제 뒤의 토큰 로그인은 별도 단계다. [그림을 크게 읽는 HTML](../assets/diagrams/ch02-unseal.html)

초기화 출력의 `Unseal Key 1`처럼 번호가 붙은 값은 완성된 해제 키가 아니라 조각 하나다. 이후 해제 키 1, 해제 키 두 개라는 표현도 조각을 가리킨다.

확인 근거: [OpenBao 문서의 Seal/Unseal 개념](https://openbao.org/docs/concepts/seal/)

## 2. 설정 파일 읽기

서버를 띄우기 전에 [server.hcl](server.hcl)과 [compose.yaml](compose.yaml)을 연결해서 읽는다. HCL 파일의 `이름 "종류" { ... }`는 종류별 설정을 중괄호 안에 모은 블록이다. 따옴표는 문자열을 나타내고 `#`로 시작하는 줄은 주석이다.

먼저 저장 위치를 정한다.

```hcl
storage "raft" {
  path    = "/openbao/file"
  node_id = "bao-1"
}
```

Raft는 OpenBao에 내장된 저장 방식으로 여러 노드가 상태를 맞추는 기능을 지원한다. 노드는 여기서 OpenBao 서버 하나를 뜻한다. 이번에는 노드 하나만 사용하므로 여러 서버의 복제나 장애 전환은 시험하지 않는다. `path`는 저장할 컨테이너 내부 디렉터리, `node_id`는 Raft 안에서 이 노드를 구별하는 이름이다.

그다음 API 연결을 받을 리스너를 정한다.

```hcl
listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = true
}
```

리스너는 서버가 연결을 기다리는 입구다. `address`의 `0.0.0.0`은 컨테이너의 모든 네트워크 인터페이스에서 8200 포트로 듣겠다는 뜻이다. 클라이언트가 목적지로 입력할 주소는 아니다.

TLS는 클라이언트와 서버 사이 통신을 보호한다. `tls_disable = true`는 실습 API를 HTTP로 열겠다는 설정이며 디스크의 비밀값 암호화를 끄는 설정은 아니다. 기본 Compose 파일에는 호스트 포트 연결이 없어 컨테이너 안의 CLI로 접속한다. 3절에서 웹 실습을 선택하면 같은 API를 호스트의 루프백 주소에서도 사용한다.

```hcl
api_addr     = "http://bao:8200"
cluster_addr = "https://bao:8201"
```

두 주소는 서버가 클라이언트나 다른 노드에 알리는 주소다. `api_addr`는 API용, `cluster_addr`는 노드 사이 통신용이며 Raft 구성에는 클러스터 주소가 필요하다. `bao`는 이 Compose 네트워크에서 서버를 찾는 서비스 이름이다. CLI 자신이 접속할 주소를 정하는 `BAO_ADDR`과도 구별한다.

API의 TLS를 껐어도 클러스터 통신은 별도의 내부 TLS를 사용하므로 `cluster_addr`에 HTTPS가 있다. 두 URL을 같은 설정으로 보고 HTTP로 맞추지 않는다. 설정 역할은 [공식 TCP 리스너 설명](https://openbao.org/docs/configuration/listener/tcp/)에서도 확인할 수 있다.

Compose의 마운트 두 줄도 살펴본다.

```yaml
volumes:
  - ./server.hcl:/openbao/config/server.hcl:ro
  - bao-data:/openbao/file
```

첫 줄은 호스트의 `server.hcl`을 컨테이너의 설정 경로에 연결하는 **bind mount**다. `:ro`는 컨테이너에서 읽기 전용으로 사용한다는 뜻이다. 두 번째 줄의 `bao-data`는 Docker가 관리하는 **이름 있는 볼륨**이다. Compose 파일 아래쪽의 `volumes: bao-data:` 선언과 연결된다. 컨테이너를 지워도 이 볼륨이 남아 있으면 서버 데이터는 남는다.

이미지의 서버 진입 스크립트는 `/openbao/config`를 설정 경로로 넘긴다. 그래서 Compose의 `command: server`만으로도 연결해 둔 설정을 읽는다. 읽는 설정 파일은 `.hcl`·`.json`이며 임의의 모든 파일을 설정으로 읽는 것은 아니다.

## 3. 서버 띄우기

호스트 PowerShell의 저장소 루트에서 시작한다.

```powershell
cd 02-server-and-unseal
```

**웹도 사용할 때만** 이 장 폴더의 PowerShell에서 **첫 `docker compose up` 전에** 다음 두 줄을 실행한다. 공용 파일이 `bao` 서비스에 `BAO_UI=true`를 설정하고 호스트의 `127.0.0.1:18202`를 컨테이너의 8200 포트에 연결한다. 이 PowerShell을 정리할 때까지 사용하면 이후의 `exec`, `restart`, `down`도 같은 파일 조합을 쓴다. CLI만 쓸 때는 바로 시작 명령으로 간다.

```powershell
$env:OPENBAO_STUDY_UI_PORT = '18202'
$env:COMPOSE_FILE = 'compose.yaml;../compose.web-server.yaml'
```

이제 서버를 시작한다.

```powershell
docker compose up -d
docker compose logs bao
```

`up -d`는 백그라운드 시작이고 `logs bao`는 서버 로그 조회다. 로그에 `Storage: raft (HA available)`와 `==> OpenBao server started!`가 보이면 프로세스가 실행 중이다. `HA available`은 고가용성 구성이 가능한 저장 방식이라는 표시이며 이번에 서버를 여러 대 띄웠다는 뜻은 아니다.

프로세스는 떠 있어도 아직 일반 비밀 조회나 로그인은 처리할 수 없다. 상태 확인·초기화·봉인 해제를 먼저 진행한다. 준비 로그가 없다면 잠시 뒤 다시 확인하고, 종료나 설정 오류가 보이면 그 오류를 해결한 다음 진행한다.

## 4. 상태 확인과 초기화

호스트 PowerShell에서 `bao` 컨테이너 셸을 연다. 이 절부터 7절까지는 같은 셸을 사용한다.

```powershell
docker compose exec bao sh
```

먼저 설정을 별도로 검사한다.

```sh
bao operator validate-config -config=/openbao/config/server.hcl
```

`operator`는 서버 운영 명령 묶음이고 `validate-config`는 `-config`로 지정한 설정을 검사한다. 문제가 없으면 `[ success ] Validate Config`가 나온다. 이 명령은 이미 실행 중인 서버에 설정을 새로 적용하는 명령이 아니다. 검사 오류가 있으면 초기화로 넘어가지 말고 파일 경로와 오류가 가리키는 설정을 확인한다.

```sh
bao status
echo $?
```

```text
Seal Type          shamir
Initialized        false
Sealed             true
Storage Type       raft
```

`Initialized false`는 이 저장소를 아직 초기화하지 않았고 `Sealed true`는 비밀값을 복호화해 서비스할 준비가 안 됐다는 뜻이다. `Storage Type raft`로 의도한 저장 방식도 확인한다.

`echo $?`는 **바로 앞 명령**의 종료 코드를 출력한다. 중간에 다른 명령을 넣으면 그 명령의 코드를 보게 된다. 여기서는 `bao status` 뒤에 곧바로 실행했으므로 결과가 `2`다. `bao status`는 해제 상태면 0, 봉인 상태면 2, 접속 오류 등 실행 오류면 1을 돌려준다. 이 상황의 2는 예상한 봉인 상태이며 서버 시작 실패와 구별한다.

`Initialized false`일 때만 **셸과 웹 중 한 곳에서 한 번** 초기화한다. 이미 초기화된 볼륨이면 보관한 키로 5절부터 진행한다.

**웹에서 초기화하려면** [02장 웹 UI](http://127.0.0.1:18202/ui/)를 연다. **Raft Storage**에서 **Create a new Raft cluster → Next**를 선택한다. **Key shares**에 `3`, **Key threshold**에 `2`를 넣고 **Initialize**를 누른다. 결과 화면을 떠나기 전에 **Key 1~3**과 **Initial root token**을 따로 보관한다. **Continue to Unseal**로 5절에 이어가고 아래 CLI 초기화는 건너뛴다. [OpenBao 2.7.2 초기화 화면](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/vault/cluster/init.hbs)

새로 띄운 단일 서버에서는 **Create a new Raft cluster**를 고른다. 다음 화면에서 조각 수를 정한다.

![Raft Storage에서 새 클러스터를 선택하는 화면](../assets/screenshots/02-raft-choice.png)

![웹 초기화 양식에 Key shares 3, Key threshold 2를 입력한 모습](../assets/screenshots/02-initialize.png)

결과 화면의 키 세 조각을 보관한 뒤 **Continue to Unseal**을 누른다. 해제에는 서로 다른 두 조각을 쓴다.

![Shamir 초기화 결과의 키·초기 root 토큰과 봉인 해제 이동 버튼](../assets/screenshots/02-shamir-result.png)

**셸에서 초기화하려면** 다음 명령을 실행한다.

```sh
bao operator init -key-shares=3 -key-threshold=2
```

`-key-shares=3`은 해제 키를 조각 3개로 나누고 `-key-threshold=2`는 그중 2개가 필요하도록 정한다. 초기화는 저장소마다 한 번만 한다. 이미 `Initialized true`라면 이전 실습의 볼륨을 다시 연결했을 수 있으므로 init을 반복하거나 데이터를 지우기 전에 보관한 키와 볼륨의 출처를 확인한다.

```text
Unseal Key 1: <해제 키 1>
Unseal Key 2: <해제 키 2>
Unseal Key 3: <해제 키 3>

Initial Root Token: <root 토큰>
```

실제 출력은 실행할 때마다 달라진다. `<해제 키 1>` 같은 표기는 출력 형식을 설명하는 자리표시자다. 실제로 나온 조각 3개와 `Initial Root Token` 값을 이 장에서만 쓸 메모에 옮겨 둔다. 초기화 명령으로 이 값들을 다시 출력받을 수는 없다.

필요한 수의 조각을 잃고 다른 사본도 없다면, 봉인된 저장소를 열 방법이 없어진다. 데이터 볼륨을 보관하는 것과 해제 키를 보관하는 것은 별개다. 이 실습의 키를 실제 서비스 키처럼 사용하지 않고, 채팅이나 공유 화면에도 붙여 넣지 않는다.

## 5. 봉인 해제

초기화 직후에는 아직 봉인 상태다. **웹으로 해제할 때**는 이 장의 UI에서 **Unseal OpenBao**를 열고 첫 번째 조각을 입력해 **Unseal**을 누른다. 이때 컨테이너 셸에서 `bao status`를 실행하면 `Unseal Progress 1/2`다. 웹에 두 번째 조각을 제출하면 로그인 단계로 넘어간다. 아래 두 `operator unseal`은 건너뛰고 셸에서 `bao status`로 `Sealed false`와 리더 상태를 확인한다. [OpenBao 2.7.2 봉인 해제 화면](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/vault/cluster/unseal.hbs)

![같은 3개 중 2개 Shamir 구성에서 조각 하나를 제출한 화면. 오른쪽 아래에 1/2 keys provided가 보인다.](../assets/screenshots/02-unseal-progress.png)

**셸에서 해제할 때**는 `bao` 컨테이너 안에서 다음 명령을 실행한다.

```sh
bao operator unseal
```

입력을 요청하면 메모의 해제 키 1을 붙여 넣는다. 입력 내용이 화면에 보이지 않는 것은 정상이다. 결과의 `Unseal Progress 1/2`는 필요한 2개 중 서로 다른 조각 1개가 제출됐다는 뜻이다.

같은 명령을 다시 실행하고 이번에는 해제 키 2를 넣는다.

```sh
bao operator unseal
```

```text
Sealed                  false
HA Mode                 standby
```

`Sealed false`면 봉인이 풀렸다. 단일 노드라도 Raft가 리더를 정하는 동안 `HA Mode`가 잠깐 `standby`로 보일 수 있다. 몇 초 뒤 다음 명령으로 `HA Mode active`인지 확인한 뒤 로그인한다.

```sh
bao status
```

상태 조회가 리더를 만드는 것은 아니다. 서버가 진행하는 리더 선출 결과를 확인하는 명령이다. standby가 계속되거나 오류가 반복되면 서버 로그를 확인한다. 봉인 조각을 계속 더 넣는 방식으로 해결하려 하지 않는다.

> **잠깐: 서로 다른 조각을 넣는다**
>
> 같은 조각을 두 번 입력해도 서로 다른 두 조각이 되지 않는다. `bao operator unseal <키>`처럼 인수로 직접 줄 수도 있지만 셸 기록에 남을 수 있으므로 이 책에서는 입력 요청 방식을 사용한다.

## 6. 로그인하고 값 저장하기

봉인 해제와 `HA Mode active`를 확인한 같은 컨테이너 셸에서 로그인한다.

```sh
bao login
```

입력을 요청하면 초기화에서 받은 `Initial Root Token`을 넣는다. 해제 키 조각을 넣는 자리가 아니다. CLI는 이 토큰을 사용자의 `~/.vault-token`에 저장한다.

브라우저에서도 조회하려면 **Method → Token**에서 같은 초기 root 토큰으로 로그인한다. 웹에서 먼저 로그인했어도 위의 `bao login`은 실행해야 이후 셸 명령이 인증된다.

서버 모드에는 dev 서버처럼 `secret/` 엔진이 미리 연결되어 있지 않다. 직접 연결한 뒤 값을 쓴다.

<details>
<summary>웹에서 KV 엔진 켜기</summary>

셸에서 엔진을 켜기 전이라면 웹의 **Secrets Engines → Enable new engine → KV → Next**로 진행해도 된다. **Path**에 `secret`을 입력하고 KV 버전 2로 **Enable Engine**을 누른다. 이미 목록에 `secret/`이 있으면 바로 그 엔진을 연다. 웹에서 값을 만들 때는 **Create secret**에서 경로 `app/db`에 `username=app`, `password=not-a-real-secret-v1`을 한 번 저장한다. 웹에서 두 작업을 마쳤다면 아래 셸에서는 `bao kv get`만 실행한다.

![app/db 경로와 두 필드를 채운 최초 저장 양식](../assets/screenshots/01-create-kv.png)

![Secrets Engine 선택 화면에서 KV를 선택한 모습](../assets/screenshots/02-engine-choice.png)

![KV 엔진을 secret 경로에 마운트할 때의 입력 화면](../assets/screenshots/02-engine-path.png)

</details>

```sh
bao secrets enable -path=secret kv-v2
```

`secrets enable`은 비밀 엔진을 활성화한다. `-path=secret`은 연결할 경로를 `secret/`으로 정하고 `kv-v2`는 버전 이력을 보관하는 KV 엔진을 선택한다. 이미 경로가 사용 중이라는 오류가 나면 이전에 이 단계를 실행했는지 먼저 확인한다. 기존 엔진을 임의로 제거하지 않는다.

```sh
bao kv put secret/app/db username=app password=not-a-real-secret-v1
bao kv get -field=password secret/app/db
```

조회에서 `not-a-real-secret-v1`을 읽으면 다음 파일 관찰을 진행할 준비가 됐다. 쓰기·읽기에서 503 봉인 오류가 나면 먼저 5절 상태를, 403 권한 오류가 나면 로그인에 사용한 토큰을 확인한다.

웹에서는 **Secrets Engines → secret/ → app/ → db**의 **Secret** 탭에서 버전 1의 `password`를 펼쳐 CLI 출력과 비교한다. 엔진과 값은 이미 만들었으므로 조회를 마치면 컨테이너 셸로 돌아간다.

봉인을 해제한 서버에서 값을 읽으면 다음과 같이 **Version 1**이 보인다. 사진은 같은 Shamir 구성의 09장 실습 화면이다.

![Shamir 실습 서버의 secret/app/db 버전 1](../assets/screenshots/09-audited-read.png)

## 7. 디스크에 무엇이 남는가

같은 컨테이너 셸에서 저장소 파일 위치를 살펴본다.

```sh
ls -la /openbao/file /openbao/file/raft
```

`ls`는 파일 목록을 보고 `-l`은 권한·소유자·크기 등을 자세히 표시한다. `-a`는 숨김 항목까지 포함한다. 이 장의 저장소 파일 중 두 개에서 방금 넣은 가짜 비밀번호의 일부를 검색한다.

```sh
grep -c not-a-real-secret /openbao/file/vault.db /openbao/file/raft/raft.db
```

`grep`은 패턴에 맞는 줄을 찾고 `-c`는 파일별로 일치하는 줄 수를 출력한다. 두 파일을 지정했으므로 결과 앞에 각각의 파일명이 붙는다.

```text
/openbao/file/vault.db:0
/openbao/file/raft/raft.db:0
```

두 결과의 `0`은 **이 시점에 이 두 파일에서 해당 문자열이 검색되지 않았다**는 관찰이다. 1절의 암호화 구조를 이해하는 보조 실험으로 읽는다. 이 검색만으로 저장소 전체의 암호화를 입증하거나 로그·메모리·다른 파일에도 평문이 없다고 결론 내릴 수는 없다. 파일을 못 읽었다는 오류와 일치 줄이 0개라는 결과도 구별한다. grep은 무일치일 때 종료 코드가 1이므로, 스크립트에서는 표시한 개수와 실행 상태를 함께 해석한다.

데이터 키 상태는 별도 명령으로 조회한다.

```sh
bao operator key-status
```

```text
Key Term            1
Install Time        <설치 시각>
Encryption Count    <암호화 횟수>
```

`Key Term`은 데이터 키의 세대 번호다. `Install Time`은 설치 시각이고 `Encryption Count`는 암호화 횟수 관련 정보다. 이는 비밀 레코드 개수나 평문 검색 결과를 뜻하지 않는다. 09장에서 데이터 키를 교체하면 새 세대가 추가되고 term이 올라간다.

## 8. 재시작하면 다시 봉인된다

먼저 컨테이너 셸을 나온다.

```sh
exit
```

호스트 PowerShell의 `02-server-and-unseal` 폴더에서 서버를 재시작한다.

```powershell
docker compose restart bao
docker compose logs bao
```

로그에서 서버가 다시 시작한 뒤 다음 두 명령을 각각 실행한다. 시작 직후 접속 오류가 나면 준비를 기다린 뒤 상태부터 확인한다.

```powershell
docker compose exec bao bao status
docker compose exec bao bao kv get secret/app/db
```

`status`에서는 `Sealed true`, `Unseal Progress 0/2`를 확인한다. 프로세스가 새로 시작되어 다시 조각을 받아야 하는 상태다. 뒤의 비밀 조회는 다음 오류로 실패하는 것이 정상이다.

```text
Code: 503. Errors:

* Vault is sealed
```

이번에는 서로 다른 해제 키 1과 3을 사용한다. 웹으로 진행한다면 같은 주소를 다시 열어 5절처럼 두 조각을 한 번씩 제출하고 아래 두 해제 명령을 건너뛴다. 셸로 진행한다면 첫 명령의 입력 요청에 키 1을, 두 번째 명령의 입력 요청에 키 3을 넣는다.

```powershell
docker compose exec bao bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```powershell
docker compose exec bao bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

호스트에서 CLI 한 번만 실행한 뒤 돌아오므로 별도의 컨테이너 셸을 열지 않아도 된다. `Sealed false`가 되고 `HA Mode active`가 된 것을 상태 명령으로 확인한 뒤 값을 읽는다.

```powershell
docker compose exec bao bao status
docker compose exec bao bao kv get -field=password secret/app/db
```

마지막 명령은 `not-a-real-secret-v1`을 출력한다. 01장의 dev 서버와 달리 서버 데이터가 `bao-data` 볼륨에 남아 있었기 때문이다. 다시 준비한 것은 프로세스 메모리의 복호화 키와 실행 상태다.

이번에도 다시 로그인하지 않았다. `restart`는 같은 컨테이너를 재시작하므로 그 안의 `~/.vault-token` 파일이 남았고, 서버 저장소에도 해당 토큰 정보가 남아 있었다. 재시작과 컨테이너 **재생성(recreate)**의 차이를 정리하면 다음과 같다.

| 대상 | 같은 컨테이너의 `restart` | `down` 뒤 `up`으로 새 컨테이너 생성 | `down -v` |
| --- | --- | --- | --- |
| 서버 프로세스 메모리 | 새로 시작하며 다시 봉인됨 | 새로 시작하며 다시 봉인됨 | 프로세스를 종료함 |
| `bao-data`의 서버 데이터 | 유지 | 기존 볼륨을 다시 연결하면 유지 | 이 장의 볼륨 제거 |
| 컨테이너의 CLI 로그인 파일 | 유지 | 이전 컨테이너와 함께 사라짐 | 이전 컨테이너와 함께 사라짐 |
| 따로 보관한 실습 키 메모 | 그대로 남음 | 그대로 남음 | Docker 명령으로 지워지지 않음 |

이 표의 재생성은 개념 비교다. 지금 추가로 `down`을 실행할 필요는 없다. 나중에 볼륨만 유지한 채 컨테이너를 새로 만들었다면 **init을 반복하지 않고**, 기존 조각으로 봉인을 푼 뒤 보관한 root 토큰으로 다시 로그인해야 한다.

## 9. 수동으로 봉인하기

침해가 의심될 때 비밀 조회와 일반 인증을 급히 막으려면 수동으로 봉인할 수 있다. 현재 서버가 해제되어 있고 CLI에 root 토큰이 저장된 상태에서 호스트 PowerShell로 실행한다.

웹에서는 왼쪽 **Seal OpenBao**를 열어 **Seal**을 선택한다. 이 절의 실습 서버가 맞는지 확인한 뒤 확인 창에서 **Seal**을 눌러 봉인한다. 아래 PowerShell의 첫 줄을 건너뛰고 두 번째 줄로 `Sealed true`를 확인한다.

![관리자 메뉴의 Seal OpenBao에서 봉인 버튼을 누르기 전 화면](../assets/screenshots/02-manual-seal.png)

<details>
<summary>봉인 확인 창과 봉인 직후의 화면</summary>

![실습 서버를 봉인하기 전 마지막 확인 창](../assets/screenshots/02-seal-confirm.png)

![봉인 후 다시 열었을 때 키 조각을 요청하는 Unseal OpenBao](../assets/screenshots/02-sealed.png)

</details>

```powershell
docker compose exec bao bao operator seal
docker compose exec bao bao status
```

`Success! Vault is sealed.` 뒤에 `Sealed true`가 보인다. 이 API에는 관리자 권한이 필요하며 여기서는 root 토큰을 사용한다. 정책 설명에서 나오는 `sudo`는 OpenBao의 capability 이름이다. 리눅스 명령 앞에 붙이는 sudo나 호스트 관리자 계정을 뜻하지 않는다. 자세한 정책은 03장에서 배운다.

봉인해도 서버 프로세스가 종료되거나 모든 API가 사라지는 것은 아니다. 상태 확인과 봉인 해제는 가능하다. 다시 비밀을 읽으려면 5절처럼 서로 다른 두 조각으로 해제한다.

## 10. 정리

서버를 띄운 PowerShell의 `02-server-and-unseal` 폴더에서 실행한다. 웹 실습에서 설정한 두 환경 변수는 `down`이 끝난 뒤 지운다.

```powershell
docker compose down -v
Remove-Item Env:COMPOSE_FILE, Env:OPENBAO_STUDY_UI_PORT -ErrorAction SilentlyContinue
cd ..
```

`down`은 컨테이너와 네트워크를 정리하고 `-v`는 `openbao-study-02_bao-data` 볼륨까지 지운다. 이제 이 장에서 저장한 데이터와 서버의 토큰 정보도 제거된다. 따로 적은 실습용 해제 키와 root 토큰은 직접 정리한다. 이 명령이 메모장 사본까지 지워 주지는 않는다.

[00장의 정리 방법](../00-setup/README.md#5-정리-방법)으로 이 장의 자원 잔여를 확인한 뒤 다음 장으로 넘어간다.

## 11. 확인 질문

먼저 자신의 말로 답해 보고 해설을 펼친다.

1. 봉인 상태에서 KV 조회가 503으로 실패하는 이유는 무엇인가?

<details>
<summary>해설</summary>

서버 프로세스와 저장소 파일은 있어도 비밀값을 복호화해 서비스할 키가 메모리에 준비되지 않았기 때문이다. 유효한 root 토큰이 있어도 봉인 해제를 대신할 수는 없다. 상태를 확인하고 필요한 수의 서로 다른 조각을 제출한 뒤 조회한다.

</details>

2. 해제 키 3개 중 2개를 잃어버리면 어떻게 되는가?

<details>
<summary>해설</summary>

이 장은 서로 다른 조각 2개를 요구하므로 남은 1개로는 봉인된 서버를 열 수 없다. 다른 곳에도 필요한 조각의 사본이 없다면 데이터 파일만 보관해 둬도 복구할 수 없다. root 토큰은 해제 키를 대신하지 않는다. 한 조각만 잃었다면 남은 서로 다른 두 조각으로는 해제가 가능하다.

</details>

3. 디스크의 저장소 파일을 통째로 복사해 가면 값을 읽을 수 있는가? 무엇이 더 필요한가?

<details>
<summary>해설</summary>

저장소 파일만으로 곧바로 비밀값을 읽는 것은 아니다. 이 Shamir 구성의 봉인된 서버를 열려면 필요한 수의 해제 키 조각이 있어야 하고, 해제한 서버의 API로 값을 조회하려면 허용된 토큰도 필요하다. 다만 이번 문자열 검색은 특정 파일에서 특정 평문이 검색되지 않았다는 관찰일 뿐, 복사본 전체에 대한 보안 검증은 아니다. 실행 중 파일을 단순 복사하는 작업의 백업 정합성도 이 실험에서 확인하지 않으며 백업은 09장에서 다룬다.

</details>

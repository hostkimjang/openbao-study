# 00. 실습 준비

이 장은 OpenBao를 설치하기 전에 전체 학습의 지도를 그리는 단계다. 무엇을 보관하는 서버인지 이해하고, 명령을 호스트와 컨테이너 중 어디에서 실행하는지 구분한다. Docker 환경을 확인하고 이미지를 받으면 01장의 첫 실습을 시작할 준비가 끝난다.

## 시작하기 전에 — 비밀번호를 꺼내는 데 왜 또 비밀이 필요한가

앱이 DB에 접속하려면 비밀번호가 필요하다. 설정 파일마다 비밀번호를 복사해 두면 어느 앱에 어떤 값이 있는지, 교체했을 때 어디까지 바꿔야 하는지 관리하기 어렵다. OpenBao는 이런 비밀값을 한곳에 보관하고 허용된 요청에만 돌려주는 서버다. 이 스터디에서는 직접 만든 가짜 비밀번호를 저장한 뒤, 앱이 읽을 파일로 전달한다.

이때 비밀번호를 아무에게나 돌려주면 중앙에 모아 둔 의미가 없다. 그래서 요청자가 누구인지 확인하는 **인증**과, 그 요청에 무엇을 허용할지 정하는 **정책**이 필요하다. 앱은 인증 자료로 로그인해 토큰을 받고, 유효한 토큰으로 값을 요청한다. 인증 자료의 첫 전달은 별도 문제로 남으며 04·05장에서 직접 다룬다.

요청자의 인증과 별도로, OpenBao는 저장소 자체를 암호화한다. 일반 서버 모드에서 **봉인(seal)**은 저장소를 여는 키가 메모리에 없어 비밀값을 읽지 못하는 상태다. 02장의 Shamir 구성에서는 운영자가 키 조각을 모아 **봉인 해제(unseal)**하면 내부 root key를 사용할 수 있게 된다. 01장의 dev 모드는 시작할 때 초기화와 해제를 자동으로 마치는 학습용 예외다. 이 구분을 두고 다음 네 이름을 읽는다.

| 이름 | 어디에 쓰는가 | 이 책의 예 |
| --- | --- | --- |
| 앱의 비밀값 | 앱이 DB나 외부 서비스에 접속할 때 쓴다 | `not-a-real-secret-v1` |
| OpenBao 토큰 | OpenBao에 요청할 때 신원을 증명한다. 정책과 수명이 붙는다 | dev 서버의 실습용 `root` |
| 봉인 해제 키 조각 | 서버가 암호화된 저장소를 열 수 있도록 해제한다 | 02장의 `Unseal Key 1` |
| root key | 저장소 안의 암호화 키 묶음을 감싼다. OpenBao 내부에서 다룬다 | 토큰처럼 CLI 요청에 넣는 값이 아니다 |

02장에서 해제 키를 넣은 뒤에도 로그인하는 이유는 두 작업의 목적이 다르기 때문이다. 봉인 해제는 서버가 저장소를 읽게 한다. 이어서 실행하는 `bao login`은 초기화 때 이미 받은 root 토큰을 CLI에 저장한다. 반면 04장의 AppRole 로그인은 인증 자료를 제출해 새 토큰을 발급받는 과정이다. `root`라는 이름이 같아도 root 토큰과 root key를 같은 값으로 생각하면 안 된다.

01~05장에서 저장하는 DB 비밀번호는 학습용 데이터다. `bao kv put`으로 저장값을 바꿔도 실제 DB 계정의 비밀번호까지 바뀌지는 않는다. 마지막 장의 앱도 실제 DB에 연결하지 않고 파일의 버전과 해시를 읽어 전달 여부를 보여 준다.

### OpenBao와 Vault라는 이름이 함께 나오는 이유

OpenBao는 HashiCorp Vault에서 갈라져 나온 비밀 관리 프로젝트다. 그래서 OpenBao CLI 이름은 `bao`지만 HTTP 헤더에는 `X-Vault-Token`, 오류에는 `Vault is sealed`, 로그인 파일에는 `.vault-token`이라는 이름이 남아 있다. 책의 명령에서 이런 이름을 보더라도 Vault를 따로 설치할 필요는 없다.

이 책에서는 접속 주소에 `BAO_ADDR`, 토큰에 `BAO_TOKEN`을 쓴다. CLI는 `BAO_*`가 설정되어 있으면 이를 우선하고, 없으면 대응하는 `VAULT_*`도 사용할 수 있다. 다른 Vault 실습에서 남긴 환경변수가 있으면 접속 주소나 토큰이 예상과 다를 수 있으니 혼용하지 않는다.

참고: [OpenBao 소개](https://openbao.org/), [CLI 환경변수](https://openbao.org/docs/commands/)

## 1. Docker 확인

저장소를 내려받은 Windows PC의 PowerShell을 연다. Docker Desktop은 Linux 컨테이너 모드로 실행되어 있어야 한다. Docker를 아직 설치하지 않았다면 [Docker Desktop의 Windows 설치 안내](https://docs.docker.com/desktop/setup/install/windows-install/)를 먼저 따른다.

PowerShell에서 아래 명령을 실행한다.

```powershell
docker version --format '{{.Server.Os}} {{.Server.Version}}'
docker compose version
```

첫 줄에 `linux`가 나와야 한다. `windows`가 나오면 Docker Desktop을 Linux 컨테이너 모드로 바꾼다. 이 자료는 `linux 29.8.2`와 `Docker Compose version v5.6.0`에서 확인했다.

첫 명령의 `--format`은 긴 버전 정보에서 서버 OS와 버전만 골라 출력한다. `{{.Server.Os}}` 같은 부분은 Docker가 치환하는 형식 문자열이므로 그대로 입력한다. 둘째 명령은 여러 컨테이너를 설정 파일 하나로 관리하는 Compose가 설치됐는지 확인한다. 서버에 연결할 수 없다는 오류가 나면 Docker Desktop이 준비됐는지 먼저 확인한다.

## 2. 이미지 받기

```powershell
docker pull openbao/openbao:2.7.2
docker pull busybox:1.37
docker pull alpine:3.22
docker run --rm openbao/openbao:2.7.2 version
```

마지막 명령이 아래처럼 출력하면 된다.

```text
OpenBao v2.7.2 (9e0a0d3c3504a0a00b45e61355afac5e35c78379), committed 2026-10-26T20:32:27Z
```

`openbao/openbao`는 서버, CLI, Agent를 모두 담은 이미지다. `busybox`는 05·10장에서 비밀 파일을 읽는 앱 역할을 하고, `alpine`은 06장에서 `openssl`로 인증서를 만들 때 쓴다. alpine 컨테이너는 실행할 때 `apk`로 openssl을 내려받으므로 인터넷 연결이 필요하다.

이미지는 컨테이너를 만드는 실행 파일 묶음이고, 컨테이너는 그 이미지로 실행한 프로세스와 격리 환경이다. `docker pull`은 이미지를 내려받기만 한다. `docker run ... version`은 그 이미지로 컨테이너 하나를 실행해 OpenBao 버전을 출력한다. `--rm`은 명령이 끝난 컨테이너를 제거한다. 이미지 자체는 다음 실습에서 쓰도록 남는다. `:2.7.2`처럼 버전을 고정하는 것은 책과 같은 명령·출력을 비교하기 위해서다.

OpenBao 이미지의 아래 특징을 알아 두면 이후 장을 읽기 쉽다.

| 항목 | 값 |
| --- | --- |
| 기본 실행 사용자 | `openbao`(UID 100, GID 1000) |
| 기본 명령 | `server -dev`(별도 지정이 없으면 dev 서버로 뜬다) |
| 설정 파일 위치 | `/openbao/config` 안의 `.hcl`·`.json` 설정 파일을 읽는다 |
| 들어 있는 도구 | `sh`, `wget`, `nc`, `sha256sum`, `timeout` |
| 없는 도구 | `curl`, `jq`, `openssl` |

## 3. 명령 표기

각 장은 저장소 루트에서 시작한다. 첫 명령 `cd NN-...`으로 그 장 폴더에 들어가고, 정리 절의 `cd ..`로 루트에 돌아온다. 코드 블록의 언어 표시로 어디서 실행하는지 구분한다.

| 표시 | 실행 위치 |
| --- | --- |
| `powershell` | 호스트의 PowerShell. 첫 명령으로 들어간 장 폴더에서 실행한다 |
| `sh` | 컨테이너 안의 셸. `docker compose exec <서비스> sh`로 들어간다 |
| `text` | 명령이 아니라 확인할 출력 |
| `openbao-console` | 로그인한 OpenBao 웹 화면의 **Console**(왼쪽 위 터미널 아이콘). 한 줄씩 입력하고 Enter를 누른다 |

예를 들어 03장에서 컨테이너 셸의 `bao kv get secret/app/db`와 웹 콘솔의 `read secret/data/app/db`는 같은 저장값을 읽는다. 셸의 `$T`는 그 셸에서만 유효하고, 웹 콘솔은 브라우저에 로그인한 토큰으로 요청한다. 실습 HTML의 **복사** 버튼은 명령을 복사한다. 실행은 각 블록에 표시한 창에서 한다.

01장에서 로그인한 뒤 왼쪽 위 **Console**을 열고 `read sys/health`를 입력해 보자. 아래쪽에 명령과 응답이 함께 뜬다. 응답의 `initialized`와 `sealed`에서 서버의 초기화·봉인 상태를 읽을 수 있다.

![Secrets Engines 아래에 열린 Browser CLI와 서버 상태 조회 응답](../assets/screenshots/00-browser-console.png)

컨테이너 셸에서 나올 때는 `exit`를 입력한다. 셸에 들어가지 않고 명령 하나만 실행할 때는 `docker compose exec bao bao status`처럼 서비스 이름 뒤에 명령을 붙인다. 첫 `bao`는 Compose 서비스 이름이고 두 번째 `bao`는 CLI 이름이다.

예를 들어 아래 한 줄은 PowerShell에서 실행한다. 아직 컨테이너를 만들기 전이므로 지금 실행할 필요는 없다.

```text
docker compose exec bao bao status
│      │       │    │   └─ OpenBao 서버의 상태를 묻는다
│      │       │    └───── 컨테이너 안의 bao CLI
│      │       └────────── compose.yaml의 서비스 이름
│      └────────────────── 이미 실행 중인 컨테이너에서 명령 실행
└───────────────────────── Docker의 Compose 기능 사용
```

### 처음 읽는 compose.yaml

각 장의 `compose.yaml`은 그 장에 필요한 컨테이너와 연결을 선언한 파일이다. YAML의 들여쓰기는 포함 관계를 나타낸다. 다음 설정 키를 알면 처음 몇 장을 읽을 수 있다.

| 키 | 읽는 방법 |
| --- | --- |
| `name` | Compose 프로젝트 이름. 같은 프로젝트의 컨테이너·볼륨·네트워크를 묶는다 |
| `services` | 실행할 서비스 목록. `bao`, `ops`, `app`은 책에서 지은 서비스 이름이다 |
| `image` | 그 서비스를 만들 이미지와 버전 |
| `command` | 이미지의 기본 명령 대신 실행할 명령 |
| `environment` | 컨테이너 안에 설정할 환경변수 |
| `ports` | 호스트 주소·포트와 컨테이너 포트를 연결한다. 호스트에 여는 설정이다 |
| `volumes` | 설정 파일이나 저장소를 컨테이너 경로에 연결한다. 끝의 `:ro`는 읽기 전용이다 |
| `profiles` | 평소 `up`에서 제외할 서비스를 이름 있는 묶음에 넣는다. `--profile agent`처럼 선택해 활성화한다 |

01장의 `127.0.0.1:8200:8200`은 ‘호스트 PC의 8200 → bao 컨테이너의 8200’을 연결한다. 그래서 호스트의 브라우저는 `127.0.0.1:8200`으로 접속한다. 컨테이너마다 자기만의 네트워크 공간이 있으므로, `ops` 안의 `127.0.0.1`은 OpenBao 서버가 아니라 ops 자신이다. 같은 Compose 네트워크에 있는 다른 컨테이너는 서비스 이름 `bao`를 서버 주소로 찾아 `http://bao:8200`으로 요청한다. 이때 서버 리스너도 다른 컨테이너에서 닿는 주소에 열려 있어야 하며, 07장은 일부러 loopback에만 묶어 접속을 거절하는 예를 본다.

`profiles`는 05장부터 운영자 준비와 Agent·앱 시작을 나눌 때 사용한다. `docker compose --profile agent up -d`는 프로필 없는 기본 서비스와 agent 프로필 서비스를 함께 시작한다. 프로필을 켰다는 사실이 봉인 해제나 인증 자료 준비를 대신하지는 않는다.

### 자주 쓰는 Compose 명령

| 명령 | 역할과 데이터에 미치는 영향 |
| --- | --- |
| `docker compose up -d` | 파일을 읽어 컨테이너를 만들고 백그라운드로 시작한다. `-d` 덕분에 터미널이 돌아온다 |
| `docker compose ps -a` | 실행 중이거나 종료된 서비스의 상태를 본다 |
| `docker compose logs bao` | `bao` 서비스의 표준 출력 로그를 본다. 설정 오류나 기동 상태를 찾는다 |
| `docker compose exec bao sh` | 실행 중인 `bao` 안에서 셸을 연다. `exit`로 돌아온다 |
| `docker compose restart bao` | 같은 컨테이너를 멈췄다 시작한다. 컨테이너 안의 일반 파일은 남는다 |
| `docker compose down` | 해당 프로젝트의 컨테이너와 네트워크를 제거한다. 이름 있는 볼륨은 남긴다 |
| `docker compose down -v` | 위 작업과 함께 선언된 이름 있는 볼륨도 지운다. 그 안의 데이터도 삭제된다 |

`up -d`는 프로세스 시작 요청이다. 서버가 초기화됐거나 봉인 해제됐다는 뜻은 아니므로 각 장에서 `bao status`나 로그를 확인한 뒤 다음 단계로 간다.

### 셸 문법을 읽는 법

`sh` 블록의 `$T`는 변수 T에 담은 값, `T=$(명령)`은 명령의 출력을 변수에 저장하는 문법이다. `BAO_TOKEN=$T bao ...`는 그 명령 한 번에만 토큰 환경변수를 지정한다. 이 문법을 PowerShell에 그대로 붙여 넣으면 안 된다.

키나 토큰을 직접 입력받는 `unseal`, `login`, `read -r` 명령은 각각 한 블록으로 둔다. 그 블록만 복사해 실행하고, 입력창에 값을 넣어 셸 프롬프트가 돌아온 다음에 뒤 블록을 실행한다. 여러 블록을 한꺼번에 복사하면 뒤 명령이 키나 비밀번호 입력으로 들어갈 수 있다.

줄 끝의 `\`는 다음 줄까지 하나의 명령이라는 뜻이다. `>`는 출력을 파일로 쓰고, `|`는 앞 명령의 출력을 뒤 명령에 넘긴다. `<nonce>`처럼 꺾쇠로 표시한 값은 실제 출력에서 받은 값으로 **꺾쇠까지 포함해 교체**한다. 예시를 그대로 입력하지 않는다. `text` 블록의 `<설치 시각>`이나 `...`는 출력의 가변 부분을 생략한 표시다.

Docker 명령은 Bash나 WSL에서도 같다. PowerShell 전용 명령은 01장의 `Invoke-RestMethod`, 출력을 거르는 `Select-String`, 09장의 `mkdir`·`Remove-Item` 정도이며 다른 셸에서는 그에 맞는 명령으로 바꾸면 된다.

기존 실습 환경에서는 PowerShell이 `-config=/경로/파일.hcl`처럼 `-`로 시작하면서 `=`와 `.`이 함께 든 인수를 Docker에 넘길 때 `.` 앞에서 둘로 나눈 사례가 있었다. 모든 PowerShell 버전의 공통 규칙은 아니다. 이 자료는 해당 옵션이 필요한 명령을 컨테이너 셸 안에서 실행하거나 스크립트로 묶어 이 차이를 피한다.

## 4. 실습 값과 키 다루기

비밀값 자리에는 `not-a-real-secret-v1`처럼 가짜임이 분명한 값만 쓴다. 회사에서 쓰는 비밀번호나 토큰을 넣어 시험하지 않는다.

초기화 때 나오는 해제 키와 root 토큰은 이 실습 안에서만 쓴다. 실습에서는 메모장에 잠시 적어 두고 써도 되지만, 운영에서는 키 보관자에게 나눠 주고 화면 기록·셸 기록·채팅에 남기지 않는다. 각 장을 마칠 때 볼륨까지 지우면 그 장의 키와 데이터는 더 이상 쓸 수 없다.

## 5. 정리 방법

각 장의 Compose 파일은 `name: openbao-study-NN`으로 프로젝트 이름을 고정한다. 그래서 컨테이너, 볼륨, 네트워크를 장 번호로 찾을 수 있다. 현재 위치와 `docker compose ps -a` 결과가 정리할 장인지 확인한다. 실습을 마쳤고 다시 쓸 데이터가 없다면 그 장 폴더에서 볼륨까지 지운다.

```powershell
docker compose down -v
```

`profiles`로 묶은 서비스를 띄운 장은 `docker compose --profile agent down -v`처럼 해당 프로필을 함께 지정해야 그 서비스도 지워진다. 필요한 명령은 각 장의 정리 절에 적었다.

남은 자원은 아래 명령으로 확인한다. 예시는 01장만 조회한다. 다른 장은 필터의 `openbao-study-01`을 그 장 이름으로 바꾼다. 세 명령 모두 아무 줄도 나오지 않으면 해당 장의 자원 정리가 끝난 것이다.

```powershell
docker ps -a --filter "label=com.docker.compose.project=openbao-study-01" --format '{{.Names}}'
docker volume ls --filter "label=com.docker.compose.project=openbao-study-01" --format '{{.Name}}'
docker network ls --filter "label=com.docker.compose.project=openbao-study-01" --format '{{.Name}}'
```

`label` 필터는 Compose가 붙인 프로젝트 표식을 조회한다. 출력이 남아 있으면 해당 장의 프로필과 정리 명령을 확인하며, 다른 프로젝트의 자원은 삭제하지 않는다.

이미지는 장마다 다시 받지 않도록 남겨 둔다. 스터디를 모두 마치고 다른 프로젝트에서도 쓰지 않을 때만 지운다.

```powershell
docker image rm openbao/openbao:2.7.2 busybox:1.37 alpine:3.22
```

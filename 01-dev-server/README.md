# 01. dev 서버로 KV v2 익히기

데이터베이스 비밀번호를 앱 코드에 직접 적어 두면 비밀번호가 바뀔 때마다 코드를 고쳐야 한다. OpenBao에 값을 보관하면 앱이나 개발 도구가 필요한 순간에 그 값을 조회하도록 구성할 수 있다. 이 장에서는 실제 DB 대신 가짜 비밀번호 하나를 저장하고, 이전 값까지 다시 꺼내 본다.

[00장](../00-setup/README.md)에서 Docker와 명령 표기를 준비했다면 시작할 수 있다. 이 장을 마치면 비밀 경로와 필드를 구별하고, CLI와 HTTP API로 같은 값을 읽으며, 버전 삭제와 영구 삭제의 차이를 설명할 수 있다. OpenBao 2.7.2의 dev 서버를 새로 사용하므로 다른 장의 데이터나 토큰은 필요하지 않다. 운영 방식의 초기화와 봉인 해제는 02장에서 다룬다.

## 1. 알아 둘 개념

**dev 서버**는 학습용 실행 방식이다. 데이터를 메모리에만 두고, 시작하자마자 초기화와 봉인 해제를 끝낸 뒤 root 토큰을 하나 만든다. 바로 값을 넣어 볼 수 있지만 서버 프로세스가 다시 시작하면 데이터가 사라진다.

OpenBao에서 값을 저장하고 꺼내는 기능을 **비밀 엔진**이라고 한다. 이 장에서 쓰는 KV는 key-value의 약자로, 이름과 값의 묶음을 저장하는 엔진이다. KV 버전 2, 곧 KV v2는 같은 비밀 경로에 값을 쓸 때마다 버전을 올리고 이전 값도 보관한다.

OpenBao는 엔진을 특정 경로에 연결해 쓴다. 이 연결을 **마운트**라고 하며 dev 서버는 `secret/`에 KV v2를 미리 연결해 둔다. 곧 실행할 명령을 예로 들면 다음처럼 읽는다.

```text
secret/app/db                 username=app password=not-a-real-secret-v1
└ secret/에 연결된 KV 엔진    └ 이 비밀에 함께 저장할 두 필드
  └ app/db라는 비밀 경로
```

`secret/app/db`는 비밀 하나를 찾아가는 경로이고, `username`과 `password`는 그 비밀 안의 필드다. 여기서 password를 바꿔 저장해도 실제 데이터베이스의 비밀번호가 바뀌지는 않는다. 이번에는 OpenBao 안의 값만 다룬다.

비밀 조회·저장처럼 보호된 API 요청에는 **토큰**이 필요하다. 토큰에 붙은 **정책**이 어떤 경로에서 무엇을 할 수 있는지 정한다. dev 서버의 root 토큰은 모든 권한을 가진 `root` 정책을 쓴다. 상태 확인과 일부 로그인 API는 토큰 없이 호출할 수 있는 예외다. 정책은 03장에서 직접 만든다.

CLI에서는 `bao kv get secret/app/db`처럼 쓰지만 실제 KV v2 API는 값을 다루는 `secret/data/app/db`와 버전 정보를 다루는 `secret/metadata/app/db`로 나뉜다. `data/`는 사용자가 만든 폴더가 아니라 KV v2 API 경로의 일부다. 이 차이는 5절에서 HTTP 요청으로 확인한다.

## 2. 서버 띄우기

호스트의 PowerShell에서 저장소 루트를 연다. `README.md`와 `01-dev-server` 폴더가 함께 보이는 위치가 루트다.

```powershell
cd 01-dev-server
docker compose up -d
```

`cd`는 이 장 폴더로 이동한다. `docker compose up`은 현재 폴더의 [compose.yaml](compose.yaml)을 읽고 서비스를 만들거나 시작한다. `-d`는 백그라운드 실행 옵션이므로 명령이 끝나면 같은 터미널을 계속 쓸 수 있다. 이때 명령이 끝났다고 OpenBao의 준비까지 끝난 것은 아니다. 이어서 `bao` 서비스의 로그를 본다.

```powershell
docker compose logs bao
```

로그에 아래 줄이 보이면 이 장의 dev 서버가 준비된 것이다. 아직 보이지 않으면 잠시 뒤 같은 로그 명령으로 다시 확인한다. 컨테이너가 종료됐거나 오류가 반복되면 다음 로그인 단계로 넘어가지 말고 [문제 해결](../appendix/troubleshooting.md#1-서버-상태와-접속)을 확인한다.

```text
Root Token: root
WARNING! dev mode is enabled! In this mode, OpenBao runs entirely in-memory
```

첫 줄은 실습에서 쓸 root 토큰이 `root`라는 뜻이다. 두 번째 줄은 메모리 기반 dev 모드라는 경고다. dev 서버는 해제 키도 출력하지만 이 장에서는 사용할 일이 없다.

Compose 설정에서 `command: server -dev`가 실행 모드를 고른다. `environment` 아래의 `BAO_DEV_ROOT_TOKEN_ID: root`는 매번 생성할 dev root 토큰의 값을 고정하고, `BAO_ADDR`은 컨테이너 안의 CLI가 접속할 서버 주소를 정한다. `BAO_ADDR` 자체가 토큰을 제공하는 것은 아니다.

`ports`의 `127.0.0.1:8200:8200`은 호스트의 127.0.0.1 주소, 호스트의 8200 포트, 컨테이너의 8200 포트 순이다. 호스트에서 HTTP API와 웹 UI에 접속하려고 이 연결을 둔다. 포트 사용 중 오류가 나면 기존 프로그램을 임의로 종료하지 말고 [포트 충돌 안내](../appendix/troubleshooting.md#1-서버-상태와-접속)를 따른다.

웹 실습도 지금 실행한 dev 서버를 그대로 쓴다. 추가 설정 없이 브라우저에서 바로 접속한다. 서버를 재시작하면 메모리에 저장한 값이 사라진다. [01장 웹 UI](http://localhost:8200/ui/)

## 3. 상태 확인과 로그인

호스트 PowerShell에서 실행 중인 `bao` 컨테이너의 셸을 연다.

```powershell
docker compose exec bao sh
```

`exec`는 이미 실행 중인 서비스 안에서 명령을 실행한다. 여기서는 `sh`라는 셸을 열었으므로, `exit`로 나올 때까지 다음 `sh` 코드 블록을 이 컨테이너 안에서 실행한다.

```sh
bao status
```

```text
Seal Type       shamir
Initialized     true
Sealed          false
Storage Type    inmem
```

`Initialized true`는 최초 초기화가 끝났고 `Sealed false`는 봉인이 풀렸다는 뜻이다. `Storage Type inmem`은 메모리에만 저장한다는 뜻이다. dev 모드가 이 준비를 자동으로 했다. `shamir`는 봉인 방식 이름으로, 02장에서 키 조각을 직접 넣으며 배운다.

이제 같은 컨테이너 셸에서 토큰을 CLI에 저장한다.

```sh
bao login root
```

여기서 `root`는 비밀번호나 리눅스 사용자 이름이 아니라 2절에서 본 토큰 문자열이다. `bao login`은 이미 받은 토큰을 `~/.vault-token`에 저장하고 이후 CLI 요청에서 쓰게 한다. `~`는 CLI를 실행하는 사용자의 홈 디렉터리이며 이 컨테이너에서는 `/home/openbao/.vault-token`이다. 호스트 Windows의 파일이 아니다. `.vault-token`이라는 이름은 OpenBao에서도 사용하는 CLI 토큰 파일명이다.

```sh
bao secrets list
```

이 명령은 서버에 마운트된 비밀 엔진 목록을 보여 준다. 결과에서 `Path`가 `secret/`인 줄의 `Type`이 `kv`인지 확인한다. 이 목록의 `kv`만으로 v2까지 구별하는 것은 아니다. 이 장의 dev 서버는 그 엔진을 KV v2로 준비한다.

> **잠깐: 봉인 해제와 로그인은 다르다**
>
> 봉인 해제는 서버가 저장소를 복호화해 서비스할 수 있게 하는 작업이다. 로그인은 CLI가 요청할 때 사용할 토큰을 준비하는 작업이다. 이 장에서는 dev 모드가 전자를 대신했고 방금 직접 후자를 했다.

## 4. 값을 쓰고 버전 보기

목표는 `secret/app/db`에 두 버전을 만드는 것이다. **각 버전은 셸이나 웹 중 한 곳에서만 저장한다.** 이미 셸로 두 버전을 만들었다면 웹에서는 6절의 조회만 한다.

**웹에서 저장할 때**는 브라우저의 로그인 화면에서 Namespace를 비워 두고 **Method → Token**을 선택해 `root`로 로그인한다. 컨테이너 셸은 열어 둔다.

1. **Secrets Engines → secret/**에서 **Create secret**을 연다. **Path for this secret**에 엔진 안의 경로인 `app/db`를 넣는다.
2. **Secret data** 첫 줄에 키 `username`과 값 `app`을 넣는다. **Add**로 줄을 추가해 키 `password`와 값 `not-a-real-secret-v1`을 넣고 **Save**를 누른다. 이제 이 경로에 버전 1이 있다.
3. `app/db`의 **Secret** 탭에서 **Create new version**을 연다. `username`은 `app`으로 두고 `password`를 `not-a-real-secret-v2`로 바꾼 뒤 한 번 저장한다. **Version 2** 메뉴에서 **Version 1**도 선택해 이전 값을 읽어 본다.

처음 저장할 때는 경로와 두 필드를 채운다. 다음 그림의 새 버전 편집 화면에서는 같은 경로에서 비밀번호만 바뀐다.

![Create secret에서 app/db 경로와 username·password 두 필드를 채운 모습](../assets/screenshots/01-create-kv.png)

![Create new version에서 기존 비밀의 password를 v2로 고친 모습](../assets/screenshots/01-edit-kv.png)

웹에서 두 번 저장했다면 아래 두 `bao kv put`은 건너뛰고 컨테이너 셸에서 `bao kv get secret/app/db`부터 실행한다. [OpenBao 2.7.2 KV 입력 화면](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/components/secret-create-or-update.hbs)

**셸에서 저장할 때**는 먼저 비밀 경로 하나에 두 필드를 쓴다.

```sh
bao kv put secret/app/db username=app password=not-a-real-secret-v1
```

`kv put`은 지정한 경로에 필드 묶음을 저장한다. `username=app`과 `password=...`는 필드 이름과 값이다. 다음 명령은 같은 경로에 값을 다시 쓴다.

```sh
bao kv put secret/app/db username=app password=not-a-real-secret-v2
```

두 번째 `put`의 결과에서 `version 2`를 찾는다. `put`은 그 경로의 필드 묶음을 새 버전으로 저장하므로 이번에도 두 필드를 모두 적었다.

**셸과 웹에서 저장한 결과는 같은 조회 명령으로 확인한다.**

```sh
bao kv get secret/app/db
```

`kv get`은 버전을 따로 고르지 않으면 최신 버전을 읽으므로 `password`에 `not-a-real-secret-v2`가 나온다.

이전 값은 버전 번호를 지정해 읽는다.

```sh
bao kv get -version=1 -field=password secret/app/db
```

`-version=1`은 1번 버전을 고르고 `-field=password`는 응답에서 password 값 하나만 출력한다. 따라서 결과는 `not-a-real-secret-v1`이다. `-field`는 표 전체 대신 값만 받아야 하는 스크립트에도 유용하다.

```sh
bao kv metadata get secret/app/db
```

`metadata get`은 저장한 비밀의 버전 정보를 조회한다. `current_version 2`와 버전별 생성 시각을 확인한다. 버전은 이 비밀 경로에 매겨지는 번호이며 서버 전체의 공통 변경 번호가 아니다.

이 절을 다시 실행해 이미 3번 이상 버전이 만들어졌다면 뒤의 버전 1·2 실험과 상태가 달라진다. 적힌 출력은 빈 dev 서버에서 한 번 순서대로 실행한 경우를 기준으로 읽는다.

## 5. CLI 요청을 HTTP API로 보기

CLI도 내부에서는 HTTP API를 호출한다. 컨테이너 셸에서 `-output-curl-string`을 붙이면 해당 조회를 curl로 표현한 문자열을 볼 수 있다. 출력된 문자열을 실행하는 단계는 아니다.

```sh
bao kv get -output-curl-string secret/app/db
```

```text
curl -H "X-Vault-Request: true" -H "X-Vault-Token: $(bao print token)" "http://127.0.0.1:8200/v1/secret/data/app/db"
```

curl은 HTTP 요청을 보내는 도구이고 `-H`는 요청 헤더를 하나 추가하는 옵션이다. 여기서는 다음 부분을 읽으면 된다.

- `X-Vault-Token` 헤더에 인증 토큰을 보낸다. 헤더 이름에는 Vault라는 이름이 남아 있다.
- `$(bao print token)`은 sh가 괄호 안 명령의 출력으로 그 자리를 채우는 명령 치환이다. `bao print token`은 CLI가 사용할 토큰을 출력하므로 실제 토큰이 든 명령이나 화면을 공유하지 않는다.
- `X-Vault-Request: true`도 CLI가 만든 요청에 포함된 헤더다. 비밀 조회를 인증하는 토큰 헤더와 구분한다.
- URL의 `/v1/`은 HTTP API의 경로 접두사다. KV **v2**와 다른 구분이므로 KV v2를 쓴다고 URL을 `/v2/`로 바꾸지 않는다.
- `secret/data/app/db`는 값 조회용 KV v2 API 경로다. CLI에서 생략했던 `data/`가 여기 나타난다.

이 이미지에는 curl이 없다. 컨테이너에 도구를 설치하는 대신 호스트 PowerShell에서 같은 요청을 보낸다. 먼저 컨테이너 셸을 나온다.

```sh
exit
```

이제 호스트 PowerShell은 `01-dev-server` 폴더에 있다. 컨테이너 안의 127.0.0.1은 그 컨테이너 자신이고 호스트의 127.0.0.1은 호스트 자신이다. 같은 문자열이지만 서로 다른 공간이며, 2절의 포트 연결 덕분에 호스트에서도 서버에 닿는다.

```powershell
$headers = @{ 'X-Vault-Token' = 'root' }
$r = Invoke-RestMethod -Uri http://127.0.0.1:8200/v1/secret/data/app/db -Headers $headers
$r.data.data
$r.data.metadata.version
```

`$headers`는 PowerShell 변수다. `@{ 이름 = 값 }`은 이름과 값의 묶음인 해시 테이블을 만들고, 여기서는 보낼 헤더 목록을 담는다. `Invoke-RestMethod`는 `-Uri`의 URL에 HTTP 요청을 보내고 JSON 응답을 PowerShell 객체로 바꾼다. `-Headers`에는 준비한 헤더 묶음을 넘긴다.

응답에서 바깥 `data` 아래의 `data`에는 username·password 같은 저장 필드가, `metadata`에는 버전 정보가 있다. 따라서 `$r.data.data`는 필드 묶음을, `$r.data.metadata.version`은 버전 번호를 꺼낸다.

이전 버전도 HTTP로 읽는다.

```powershell
(Invoke-RestMethod -Uri 'http://127.0.0.1:8200/v1/secret/data/app/db?version=1' -Headers $headers).data.data.password
```

`?version=1`은 URL의 질의 매개변수로 CLI의 `-version=1`에 해당한다. 괄호 안에서 요청한 뒤 괄호 밖의 `.data.data.password`로 응답 속성을 따라간다. 앞의 두 출력과 이 출력을 순서대로 보면 다음과 같다.

```text
password             username
--------             --------
not-a-real-secret-v2 app
2
not-a-real-secret-v1
```

첫 묶음은 최신 필드, 그다음 `2`는 최신 버전 번호, 마지막 줄은 지정한 1번 버전의 비밀번호다.

이번에는 일부러 틀린 토큰을 보낸다. 다음 명령은 거부 응답을 확인하려는 실험이므로 오류가 나오는 것이 정상이다.

```powershell
Invoke-RestMethod -Uri http://127.0.0.1:8200/v1/secret/data/app/db -Headers @{ 'X-Vault-Token' = 'wrong' }
```

HTTP 403과 `permission denied`가 담긴 오류를 확인한다. PowerShell 버전에 따라 오류를 표시하는 모양은 다를 수 있다. 이 거부는 서버 중단이 아니라 잘못된 토큰으로 보호된 경로를 요청한 결과다. 정상 요청에는 다시 `root`가 든 `$headers`를 사용한다.

토큰 없이 부를 수 있는 상태 확인 API도 호출한다.

```powershell
Invoke-RestMethod -Uri http://127.0.0.1:8200/v1/sys/health
```

결과에서 `initialized : True`, `sealed : False`, `version : 2.7.2`를 확인한다. 이 API는 로드밸런서나 모니터링이 서버 상태를 살필 때 사용한다. 상태 조회가 된다고 비밀값 조회 권한까지 생기는 것은 아니다.

## 6. 웹 UI 둘러보기(선택)

4절에서 셸이나 웹으로 만든 `secret/app/db`의 두 버전을 화면에서 비교한다. 여기서는 두 버전을 조회만 한다.

아래 그림은 **2026-11-12에 OpenBao 2.7.2 전용 격리 서버의 18200 포트에서 가짜 v1·v2 값으로 촬영한 화면**이다. 실습에서는 2절에서 띄운 서버의 **`http://localhost:8200/ui/`**를 사용한다.

**1단계: 토큰으로 로그인한다**

호스트 브라우저에서 `http://localhost:8200/ui/`를 연다. 이미 로그인했다면 2단계로 간다. 로그인 화면에서는 Namespace를 비워 두고 Method에서 Token을 고른다. Token 입력란에 실습 토큰 `root`를 넣고 **Sign In**을 누른다.

![OpenBao 2.7.2 로그인 화면. Namespace는 빈칸이고 Method는 Token을 선택한다.](../assets/screenshots/01-login.png)

이 UI는 토큰을 영구 저장하지 않는다는 경고를 표시한다. 새로고침하면 다시 로그인해야 하므로 같은 실습 토큰으로 로그인한다. 새로고침 뒤 로그인 화면이 나왔다고 서버 데이터까지 사라진 것은 아니다.

화면 자체가 열리지 않으면 2절의 서버 로그와 호스트 포트 연결부터 확인한다. 토큰이 거부되면 Method와 입력값을 확인한다. 이번 dev 서버의 토큰은 초기화에서 받은 임의 문자열이 아니라 Compose에 고정한 `root`다.

**2단계: 비밀 엔진에서 app/db로 이동한다**

로그인 후 **Secrets Engines** 화면에서 `secret/`을 선택한다. 이어서 `app/`을 열고 `db`를 선택한다. UI는 엔진 안의 경로를 탐색하도록 구성되어 있다.

![Secrets Engines에서 secret/ KV 엔진을 선택하는 화면.](../assets/screenshots/01-engines.png)

CLI의 `secret/app/db`에서 `secret/`은 엔진이고 `app/db`는 그 안의 비밀 경로다. UI의 경로에 API용 `data/`를 직접 넣지 않는다. `data/`는 HTTP API가 사용하는 경로 구분이며 UI의 앱 경로는 `app/db`다.

**3단계: Secret 탭에서 최신 버전을 읽는다**

`db`의 **Secret** 탭에는 `password`와 `username` 필드가 마스킹되어 보이고, 현재 버전은 **Version 2**로 표시된다. 4절에서 두 번 저장했으므로 최신 버전이 2인 것이다. 마스킹은 화면에서 값을 가리는 표시다. 앞에서 CLI로 읽은 비밀과 별개의 값이 아니다.

![app/db의 Secret 탭. password와 username이 마스킹되어 있고 Version 2가 선택되어 있다.](../assets/screenshots/01-secret.png)

버전 번호가 다르거나 경로가 보이지 않으면 로그인 토큰, 선택한 엔진·경로, 4절을 몇 번 실행했는지 확인한다. 같은 `put`을 추가로 실행하면 버전이 더 늘어날 수 있다.

**4단계: 이전 버전과 변경 내역을 찾아본다**

**Version 2** 드롭다운을 열면 **Version 1**을 선택할 수 있다. 이전 버전을 선택해 보는 것은 과거 값을 조회하는 동작이다. 그 선택만으로 최신값을 덮어쓰지는 않는다. 메뉴의 **View version history**는 버전 이력을, **View diff**는 버전 사이의 차이를 살펴보는 기능이다. 실습에서는 password를 v1에서 v2로 바꾸고 username은 `app`으로 유지했다는 점과 연결해 읽는다.

![Version 2 드롭다운에서 Version 1, View version history, View diff 항목을 볼 수 있는 화면.](../assets/screenshots/01-versions.png)

<details>
<summary>이전 값·이력·차이 화면 펼치기</summary>

**Version 1**에서 첫 값을 읽고 **View version history**에서 두 번의 저장 시점을 찾는다. **View diff**를 열어 두 버전 사이에서 어느 필드가 바뀌었는지 확인한다.

![버전 메뉴에서 고른 과거 버전 1](../assets/screenshots/01-version-one.png)

![app/db의 버전 이력](../assets/screenshots/01-version-history.png)

![두 버전의 password를 비교하는 View diff 화면](../assets/screenshots/01-version-diff.png)

</details>

여기서는 조회만 하고 다음 절로 넘어간다. 이어지는 삭제 실습은 최신 버전이 2인 상태를 전제로 한다. UI에서 값을 새로 저장했다면 그 전제가 달라진다.

이제 호스트 PowerShell로 돌아간다. 다음 절의 삭제와 복구는 방금 비교한 두 버전을 대상으로 한다.

## 7. 지우기, 되살리기, 영구 삭제

현재 `secret/app/db`에는 1번·2번 버전이 있다. KV v2의 `delete`는 버전에 삭제 표시를 남겨 나중에 되살릴 수 있고, `destroy`는 해당 버전의 데이터를 영구 삭제한다.

웹에서는 **Secret** 탭에서 버전 2를 고르고 **Delete**를 누르면 세 선택지가 보인다. **Delete this version**은 선택한 버전에 삭제 표시를 남긴다. **Destroy this version**은 선택한 버전의 데이터를 영구 삭제한다. **Destroy all versions**는 모든 버전과 메타데이터까지 없애므로 이 실습에서는 선택하지 않는다. 처음에는 **Cancel**로 닫고 아래 셸 명령을 한 줄씩 실행해 보자. 웹에서 이미 **Delete this version**으로 2번을 삭제했다면 아래 첫 `delete`는 건너뛰고 `get`으로 결과를 확인한다.

<details>
<summary>웹에서 버전 2 복구와 버전 1 영구 삭제 따라 하기</summary>

웹에서 삭제부터 복구까지 해 보려면 먼저 버전 2를 선택한다. **Delete this version**으로 삭제하면 **Undelete**가 나타난다. 버전 2를 되살려 읽은 뒤, 버전 메뉴에서 **Version 1**을 골라 **Destroy this version**을 진행한다. 웹에서 끝낸 단계는 아래 셸 예제에서 조회로만 확인한다.

![버전 2 삭제 대화상자의 삭제·영구 삭제 선택지](../assets/screenshots/01-delete-options.png)

![삭제 표시된 버전 2에 나타난 Undelete 버튼](../assets/screenshots/01-deleted-version.png)

![버전 1만 골라 Destroy this version을 선택한 화면](../assets/screenshots/01-destroy-one.png)

</details>

호스트 PowerShell에서 다시 `bao` 컨테이너 셸로 들어간다.

```powershell
docker compose exec bao sh
```

최신 버전을 삭제한 뒤 조회한다.

```sh
bao kv delete secret/app/db
bao kv get secret/app/db
```

버전을 지정하지 않은 `delete`는 최신 버전인 2번에 삭제 표시를 남긴다. 뒤의 `get`은 비밀 필드 없이 메타데이터를 보여 주고 `deletion_time`에 시각이 찍힌다. 이를 토큰 권한 오류와 혼동하지 않는다. 이번에는 의도한 삭제 상태다.

```sh
bao kv undelete -versions=2 secret/app/db
bao kv get -field=password secret/app/db
```

`undelete`는 지정 버전의 삭제 표시를 취소한다. `-versions=2`에서 복수형 옵션 이름을 주의한다. 복원한 뒤에는 다시 `not-a-real-secret-v2`를 읽는다.

이제 최신 버전 2는 그대로 두고 과거 버전 1만 영구 삭제한다.

```sh
bao kv destroy -versions=1 secret/app/db
```

`rollback`은 과거 버전의 내용을 새 최신 버전으로 복사하는 명령이다. 이미 영구 삭제한 1번 버전을 대상으로 하면 복사할 데이터가 없으므로 다음 명령은 의도적으로 실패한다.

```sh
bao kv rollback -version=1 secret/app/db
```

```text
Cannot roll back to a version that has been destroyed
```

여기까지 오면 1번 버전은 복구할 수 없고 2번 버전은 조회 가능한 상태다. 조회·rollback에는 단수형 `-version`, 삭제 취소·영구 삭제에는 복수형 `-versions`를 썼다는 차이도 함께 기억한다.

참고로 `bao kv metadata delete secret/app/db`는 이 경로의 모든 버전과 메타데이터를 한꺼번에 지운다. 다음 절에서 재시작에 따른 소실을 관찰할 것이므로 지금은 이 참고 명령을 실행하지 않는다.

## 8. 재시작하면 데이터가 사라진다

컨테이너 셸을 나온다.

```sh
exit
```

호스트 PowerShell에서 같은 컨테이너의 서버 프로세스를 다시 시작한다.

```powershell
docker compose restart bao
```

`restart`는 컨테이너를 삭제하고 새로 만드는 명령이 아니다. 서버 로그에 2절의 준비 메시지가 다시 보이는지 확인한 뒤 조회한다. 시작 직후의 연결 오류는 데이터가 없다는 결과와 다르므로 준비를 기다린다.

```powershell
docker compose logs bao
docker compose exec bao bao kv get secret/app/db
```

첫 `bao`는 Compose 서비스 이름, 두 번째 `bao`는 컨테이너에서 실행하는 CLI 이름이다. 셸을 따로 열지 않고 조회 한 번만 실행한 것이다.

```text
No value found at secret/data/app/db
```

이 결과는 토큰 거부가 아니라 해당 경로의 값이 없다는 뜻이다. dev 서버는 재시작할 때마다 빈 메모리 저장소로 시작하므로 방금 저장했던 버전도 남지 않는다.

그런데 왜 다시 로그인하지 않았는가? 같은 컨테이너를 재시작했으므로 3절의 `/home/openbao/.vault-token` 파일은 남아 있다. 서버도 Compose 설정에 따라 같은 문자열 `root`를 토큰으로 다시 만들었다. CLI가 파일에서 가져온 문자열을 새 서버가 받아들이는 것이다. 컨테이너를 제거하고 재생성하면 이 로그인 파일의 유지 조건도 달라진다.

운영에 dev 서버를 사용하지 않는 이유도 여기에 있다. 데이터가 프로세스 종료와 함께 사라지고, 수동 초기화·봉인 해제 등 키 관리 절차를 dev 모드가 자동 처리한다. 이 예제는 root 토큰까지 쉽게 알 수 있는 문자열로 고정했다. 실제 비밀번호를 넣지 않고 학습과 개발 시험에만 사용한다.

## 9. 정리

호스트 PowerShell의 `01-dev-server` 폴더에서 실행한다.

```powershell
docker compose down -v
cd ..
```

`down`은 이 Compose 프로젝트의 컨테이너와 네트워크를 정리한다. `-v`는 연결된 익명 볼륨과 이 Compose에서 선언한 이름 있는 볼륨도 제거하는 옵션이다. 이미지와 호스트의 README·설정 파일은 이 명령으로 지워지지 않는다. `cd ..`로 저장소 루트로 돌아가면 다음 장을 시작할 수 있다. 자원 확인 방법은 [00장의 정리 방법](../00-setup/README.md#5-정리-방법)을 참고한다.

## 10. 확인 질문

각 질문의 답을 먼저 생각한 뒤 해설을 펼쳐 확인한다.

1. `bao kv get secret/app/db`가 실제로 호출하는 API 경로는 무엇인가?

<details>
<summary>해설</summary>

값 조회 경로는 `/v1/secret/data/app/db`다. `secret/`은 엔진 마운트 경로이며 `data/`는 KV v2의 값 조회 API에 붙는다. `/v1/`은 HTTP API 접두사여서 KV v2의 버전 번호와 구별한다. 버전 메타데이터를 직접 다루는 API는 `secret/metadata/app/db`를 사용한다.

</details>

2. `delete`한 버전과 `destroy`한 버전은 무엇이 다른가?

<details>
<summary>해설</summary>

`delete`는 삭제 표시를 남기므로 `undelete -versions=...`로 되살릴 수 있다. `destroy`는 그 버전의 데이터를 영구 삭제하므로 undelete하거나 rollback의 원본으로 사용할 수 없다. 이번 실습에서는 최신 2번을 삭제·복원하고 과거 1번을 영구 삭제했다.

</details>

3. dev 서버를 운영에 쓰면 안 되는 이유를 두 가지 들어 보자.

<details>
<summary>해설</summary>

데이터가 메모리에만 있어 재시작하면 사라지고, 초기화와 봉인 해제를 자동 처리해 운영의 키 관리 절차를 대신한다. 이 장의 구성은 root 토큰도 `root`로 고정하고 HTTP를 사용한다. 바로 실험하기 위한 편의 설정을 운영의 데이터 보존·권한·통신 보호 조건으로 받아들이면 안 된다.

</details>

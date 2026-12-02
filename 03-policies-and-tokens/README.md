# 03. 정책과 토큰

01장에서는 모든 권한이 있는 root 토큰으로 값을 읽고 썼다. 앱이 비밀번호 하나를 읽기만 하면 된다면 그런 권한까지 줄 필요는 없다. 이번에는 읽을 경로만 정한 정책을 만들고, 그 정책이 붙은 토큰으로 허용과 거부를 확인한다.

이 장을 마치면 정책과 토큰의 관계를 설명하고, 토큰의 남은 수명·갱신 상한·사용 횟수·폐기를 구별할 수 있다. [01장](../01-dev-server/README.md)의 KV v2 경로를 알고 있다고 가정한다. [02장](../02-server-and-unseal/README.md)의 서버나 해제 키는 사용하지 않는다. OpenBao 2.7.2 dev 서버를 새로 띄워 정책 실험에 집중하며 다른 장의 데이터는 이어지지 않는다.

## 1. 알아 둘 개념

**토큰**은 보호된 API 요청에 제시하는 자격증명이다. 토큰마다 정책 목록, 남은 수명인 TTL(time to live), 갱신 가능 여부 등이 붙는다. 상태 확인·일부 로그인처럼 토큰이 필요 없는 API는 예외다.

`bao login root`는 이미 발급된 root 토큰을 CLI에 저장한 예였다. 04장의 AppRole은 자격증명으로 로그인해 새 토큰을 발급받는 예다. 토큰을 CLI에 저장하는 일과 서버에서 새 토큰을 발급하는 일을 구별한다.

**정책**은 API 경로와 그 경로에서 허용할 동작(capabilities)을 적은 규칙이다. 토큰에 붙은 정책 전체를 함께 살펴 요청을 허용할지 판단하며, 어떤 정책에서도 허용하지 않은 경로는 기본적으로 거부한다. `deny`가 명시되면 다른 허용보다 우선한다.

| 동작 | 뜻 |
| --- | --- |
| `read` | 값 조회 |
| `create`, `update` | 새 값 쓰기, 기존 값 바꾸기 |
| `patch` | 일부 필드만 바꾸기 |
| `delete` | 삭제 |
| `list` | 하위 키 목록 보기 |
| `sudo` | 추가 관리자 권한이 필요한 경로에서 요구하는 capability |
| `deny` | 다른 정책이 허용해도 막는다 |

`sudo`는 OpenBao 정책의 이름이며 운영체제의 sudo 명령과 다르다. 각 API가 요구하는 capability에 맞춰 권한을 주어야 하므로, API 이름에 create가 있다고 언제나 `create` capability를 쓰는 것은 아니다. 8절의 토큰 발급 경로에서 실제 예를 본다.

이 장의 기본 설정에서는 토큰을 만들 때 `default` 정책도 함께 붙는다. 이 정책은 자기 토큰 조회(`auth/token/lookup-self`), 갱신, 회수(`auth/token/revoke-self`) 같은 기본 권한을 준다. default를 제외하는 옵션도 있지만 여기서는 기본값을 사용한다.

KV v2의 값을 읽으려면 CLI에서 보이는 `secret/app/*`가 아니라 실제 API 경로인 `secret/data/app/*`에 권한을 준다. [policies/app-read.hcl](policies/app-read.hcl)에 이 규칙이 들어 있다. 파일 내용은 3절에서 읽는다.

![토큰의 app-read 정책이 실제 KV v2 경로를 검사해 읽기를 허용하고 쓰기와 다른 경로 조회를 거부하는 흐름](../assets/diagrams/ch03-policy.png)

CLI의 짧은 경로를 그대로 정책에 넣지 않고, 실제 API 경로의 `data/`와 요청 동작을 함께 맞춘다. 그림은 `policies/app-read.hcl`의 규칙을 읽는 개념도다. [그림을 크게 읽는 HTML](../assets/diagrams/ch03-policy.html)

## 2. 준비

호스트 PowerShell의 저장소 루트에서 시작한다.

```powershell
cd 03-policies-and-tokens
docker compose up -d
```

`up -d`는 이 장의 [compose.yaml](compose.yaml)을 읽어 dev 서버를 백그라운드에서 시작한다. 기본 구성은 컨테이너 안의 CLI로 사용한다.

### 브라우저와 셸을 같은 서버에 연결하기

이미 이 장의 셸에서 실습하고 있다면 그 창을 열어 둔다. **03장 폴더에서 연 호스트 PowerShell**에서 아래 두 줄을 실행한다. [웹 접속용 Compose 파일](../compose.web-dev.yaml)은 이 장의 네트워크에 작은 nginx 서비스 하나를 추가한다. `--no-deps web-ui`로 이 서비스만 시작하므로 기존 dev 서버의 메모리와 셸 변수 T를 그대로 쓸 수 있다.

```powershell
$env:OPENBAO_STUDY_UI_PORT = '18203'
docker compose -f compose.yaml -f ../compose.web-dev.yaml up -d --no-deps web-ui
```

[03장 OpenBao 로그인 화면](http://127.0.0.1:18203/ui/)에서 **Method → Token**을 선택하고 이 실습의 관리자 토큰 `root`로 로그인한다. 01장 주소의 8200과 03장 주소의 18203은 서로 다른 서버다. 화면이 열리면 브라우저를 그대로 두고, PowerShell에서 서버 로그를 확인한 뒤 컨테이너 셸로 들어간다. 이미 셸에 들어가 있다면 다음 두 줄은 건너뛴다.

```powershell
docker compose logs bao
docker compose exec bao sh
```

서버가 준비되지 않았거나 컨테이너가 종료됐다면 로그의 오류부터 확인한다. 이후 8절까지 같은 `bao` 컨테이너 셸을 사용한다.

<details>
<summary>두 실습 경로를 웹에서 준비하기</summary>

관리자 창의 **Secrets Engines → secret/ → Create secret**에서 아래 사진처럼 `app/db`에 두 필드를 저장한다. 같은 양식을 다시 열어 이번에는 경로를 `other/api`로, 필드를 `key=not-a-real-api-key`로 지정한다. 5절에서 같은 토큰으로 두 경로를 읽어 결과를 비교한다. 두 값을 웹에서 저장했다면 아래 셸에서는 `bao login root`만 실행한다.

![app/db에 username과 password를 입력한 최초 저장 양식](../assets/screenshots/01-create-kv.png)

</details>

```sh
bao login root
bao kv put secret/app/db username=app password=not-a-real-secret-v1
bao kv put secret/other/api key=not-a-real-api-key
```

로그인한 root 토큰은 컨테이너의 `~/.vault-token`에 저장된다. 두 경로에 가짜 값을 넣은 이유는 `app/db` 읽기는 허용하고 `other/api` 읽기는 거부되는지 비교하기 위해서다. 실제 회사 비밀번호나 API 키는 사용하지 않는다.

Compose는 호스트의 `./policies` 폴더를 컨테이너 `/policies`에 읽기 전용(`:ro`)으로 연결한다. 이제 웹이나 셸에서 이 파일의 규칙을 서버에 등록해 보자.

## 3. 정책 등록

이 장의 읽기 정책은 다음과 같다.

```hcl
path "secret/data/app/*" {
  capabilities = ["read"]
}
```

`path`는 규칙을 적용할 API 경로다. 이 예제의 끝 `*`는 `app/` 뒤에 이어지는 경로들을 포함하는 glob이며 `app/db`도 들어간다. `capabilities`의 대괄호는 허용 동작 목록이고 여기서는 `read` 하나만 넣었다. 정책 파일을 작성하는 것만으로 토큰의 권한이 바뀌지는 않는다. 먼저 서버에 이름을 붙여 등록한다.

**웹에서 등록하려면** 왼쪽 메뉴의 **Policies → ACL Policies → Create ACL policy**로 들어간다. **Name**에 `app-read`를 입력하고 **Policy**에 위 HCL을 붙여 넣은 뒤 **Create policy**를 누른다. 이미 셸에서 등록했다면 목록의 `app-read`를 열어 규칙을 읽으면 된다.

![03장 정책 생성 화면. Name은 app-read이고 Policy 편집기에는 secret/data/app/*의 read 규칙이 들어 있다.](../assets/screenshots/03-create-policy.png)

<details>
<summary>저장한 app-read 정책 보기</summary>

저장한 정책을 다시 열어 경로 끝의 `*`와 `read`를 확인한다. 다음 절에서 이 이름을 토큰에 붙인다.

![등록된 app-read 정책에서 secret/data/app/*의 read 규칙을 확인하는 화면](../assets/screenshots/03-policy-saved.png)

</details>

**셸에서 등록하려면** 아래 한 줄을 실행한다. 브라우저에서 이미 저장했다면 바로 조회로 넘어간다.

```sh
bao policy write app-read /policies/app-read.hcl
```

**두 경로의 결과 확인.** `bao` 컨테이너의 sh에서 다음 두 줄을 실행한다. 브라우저에서 저장한 정책도 같은 이름과 규칙으로 나온다.

```sh
bao policy list
bao policy read app-read
```

`policy write`의 `app-read`는 등록할 정책 이름, 뒤의 경로는 읽을 파일이다. 같은 이름으로 다시 쓰면 서버의 정책 내용을 갱신한다. `policy list`에서 `app-read`, `default`, `root`를 찾고 `policy read app-read`로 방금 본 본문이 등록됐는지 확인한다.

아직 root로 읽고 쓰는 상태다. 읽기 전용 정책이 실제로 적용되는지는 그 정책을 붙인 새 토큰으로 확인해야 한다.

## 4. 정책을 붙인 토큰 만들기

이제 같은 서버에서 관리자가 읽기 전용 토큰을 하나 발급한다. 아래 두 방법 중 하나를 고른다. 이후 실습은 두 방법 모두 같은 컨테이너 셸의 변수 `T`를 사용한다.

**셸에서 발급하고 T에 바로 담기**

```sh
T=$(bao token create -policy=app-read -ttl=10m -explicit-max-ttl=20m -field=token)
```

`token create`는 현재 요청을 인증하는 root 토큰으로 새 토큰을 만든다. 옵션을 하나씩 읽으면 다음과 같다.

- `-policy=app-read`: 서버에 등록한 app-read 정책을 붙인다. 기본 설정의 default도 함께 붙는다.
- `-ttl=10m`: 처음 발급할 때 수명을 10분으로 요청한다. `m`은 분, `s`는 초, `h`는 시간 단위다.
- `-explicit-max-ttl=20m`: 갱신해도 발급 시각에서 20분을 넘기지 못하는 명시적 상한을 둔다.
- `-field=token`: 전체 응답 대신 토큰 문자열만 출력한다.

`$(...)`는 괄호 안 명령의 표준 출력을 꺼내는 sh 문법이다. `T=...`가 그 문자열을 셸 변수 T에 저장하므로 화면에는 토큰이 따로 출력되지 않는다. T는 지금 이 셸에서만 사용할 변수 이름이다. 셸을 나왔다가 새로 열면 변수가 없어지지만 서버의 토큰까지 즉시 사라지는 것은 아니다.

**웹에서 발급하고 같은 T로 이어가기.** 셸에서 이미 발급했다면 이 단락을 건너뛴다. 관리자 브라우저에서 왼쪽 위 터미널 모양 **Console**을 누르고 아래 한 줄을 입력한다. 이 입력란은 현재 브라우저 로그인으로 OpenBao API를 호출한다. `write` 뒤에는 API 경로와 필드를 적는다.

```openbao-console
write -format=json auth/token/create policies=app-read ttl=10m explicit_max_ttl=20m
```

관리자 창의 발급 결과다. 로그인에 쓸 값은 `auth.client_token`이다. 사진에서는 토큰과 관리용 식별자 `accessor`를 가렸다.

![관리자가 app-read 정책과 TTL을 지정해 발급한 토큰의 JSON 응답](../assets/screenshots/03-token-issue.png)

응답의 `auth.client_token` 값만 복사한다. `auth.accessor`는 8절에서 배울 관리용 식별자다. 컨테이너 sh에서 다음 한 줄을 실행한 뒤, 방금 복사한 토큰을 붙여 넣고 Enter를 누른다. `-s`는 입력을 화면에 표시하지 않는다. 발급 응답에는 실제로 사용할 수 있는 실습 토큰이 들어 있으므로 그 화면을 공유하지 않는다.

```sh
IFS= read -rs T
```

새 토큰으로 자기 정보를 조회한다.

```sh
BAO_TOKEN=$T bao token lookup
```

명령 앞의 `BAO_TOKEN=$T`는 **이번 명령 하나에만** T의 토큰을 쓰게 한다. `bao login`을 다시 한 것이 아니므로 로그인 파일의 root 토큰은 바뀌지 않는다. 뒤에서 이 접두사가 없는 관리 명령은 계속 root로 실행한다.

조회 결과에서는 다음 항목을 확인한다.

```text
explicit_max_ttl    20m
policies            [app-read default]
renewable           true
ttl                 9m59s
```

`policies`는 실제 부착된 정책, `renewable true`는 갱신 가능한 토큰이라는 표시다. `ttl`은 조회 시점의 남은 시간이므로 정확히 9m59s일 필요는 없다. app-read에는 자기 토큰 조회 규칙이 없지만 default가 그 권한을 허용해서 이 조회가 된다.

T는 갱신하지 않으면 발급 후 10분에 만료된다. 6절까지 이어서 진행한다. 중간에 시간이 지나 거부되면 이 절의 발급 명령으로 T를 새로 만들고 자기 조회부터 확인한다. 셸을 다시 열었다면 로그인 파일 상태를 확인하고 변수 발급 단계도 다시 해야 한다.

## 5. 허용과 거부 확인

**브라우저에서 제한 토큰으로 읽어 보기.** 새 시크릿 창에서 [03장 로그인 화면](http://127.0.0.1:18203/ui/)을 열고 **Token** 칸에 4절에서 발급받은 토큰 문자열을 넣는다. T를 셸에서 발급했다면 그 셸에서 `printf '%s\n' "$T"`로 한 번 확인해 옮긴다. 관리자 창은 열어 둔다. 시크릿 창 왼쪽 위 **Console**에서 다음 줄을 하나씩 실행한다.

```openbao-console
read secret/data/app/db
```

이제 **비공개 창**에서 보고 있는 결과다. 같은 줄에서 요청 경로 `secret/data/app/db`와 응답 안의 예제 비밀번호를 짝지어 보자.

![제한 토큰으로 허용된 app/db 값을 읽은 웹 콘솔](../assets/screenshots/03-read-ok.png)

응답의 `data`에서 `not-a-real-secret-v1`을 찾는다. 이번에는 같은 토큰으로 다른 경로를 읽는다.

```openbao-console
read secret/data/other/api
```

이 요청은 `app/*` 바깥을 읽어서 403이다. 마지막으로 `app` 안에 어떤 이름들이 있는지 물어본다.

```openbao-console
list secret/metadata/app
```

이 요청도 403이다. **알고 있는 주소의 값을 읽는 권한과 폴더에서 이름을 찾는 권한은 따로 준다.** 웹에서 `secret/` 엔진은 보이지만 `app-read`에는 목록을 볼 권한이 없다. 아래 셸 명령으로도 두 경로와 쓰기 권한을 비교해 본다.

![제한 토큰으로 연 Browser CLI. other/api 읽기와 app 폴더 목록 조회에 403 permission denied가 표시된다.](../assets/screenshots/03-token-access.png)

지금은 서버가 준비되어 있고 T가 유효한 상태여야 한다. 다음 첫 줄은 성공, 두 번째와 세 번째는 실패해야 하는 실험이다. 모두 T를 사용한다.

```sh
BAO_TOKEN=$T bao kv get -field=password secret/app/db
BAO_TOKEN=$T bao kv put secret/app/db password=changed
BAO_TOKEN=$T bao kv get secret/other/api
```

첫 명령은 `not-a-real-secret-v1`을 읽는다. 두 번째는 같은 경로라도 쓰기 권한이 없고, 세 번째는 허용한 경로 바깥이므로 `Code: 403`과 `* permission denied`로 거부된다. 실패한 쓰기로 값이 changed로 바뀌지는 않는다.

첫 조회부터 실패했다면 이 실험의 의도한 거부와 구별한다. T가 만료됐거나 변수가 비었는지 확인하고, 4절의 발급·조회로 돌아간다. 토큰이 유효하다면 `app-read` 본문의 `data/` 경로와 등록 상태를 확인한다.

다음에는 비밀을 읽거나 쓰는 대신 토큰의 경로별 권한을 조사한다.

```sh
bao token capabilities $T secret/data/app/db
bao token capabilities $T secret/data/other/api
```

결과는 각각 `read`, `deny`다. 여기서는 `BAO_TOKEN=$T` 접두사가 없으므로 **요청은 로그인 파일의 root 토큰으로 보내고 조사할 대상으로 T를 지정**한다. 제한 토큰으로 비밀을 요청한 앞의 실험과 주체가 다르다. 조사 경로도 CLI 축약 경로가 아닌 API 경로다.

비공개 창에서는 `write sys/capabilities-self path=secret/data/app/db`로 현재 로그인한 토큰의 권한을 묻는다. 결과의 `read`가 바로 앞 조회가 성공한 이유다.

![제한 토큰이 자기 권한을 조회해 read를 받은 결과](../assets/screenshots/03-capabilities.png)

## 6. TTL과 갱신 한도

시크릿 창의 Console에서 `read auth/token/lookup-self`를 실행해 `ttl`과 `explicit_max_ttl`을 찾는다. 같은 시각에 컨테이너의 `BAO_TOKEN=$T bao token lookup`과 비교하면 남은 수명은 조금 줄어들 수 있지만 정책과 최대 수명은 같다. TTL은 웹 콘솔의 API 응답에서 초 단위로 표시된다.

`explicit_max_ttl`은 1,200초다. `ttl`은 지금부터 몇 초 남았는지 알려 주므로 사진을 찍은 시점에 따라 달라진다.

![lookup-self 결과의 policies·ttl·explicit_max_ttl 필드](../assets/screenshots/03-token-lookup.png)

**갱신도 한쪽에서만 한다.** 시크릿 창에서 `write auth/token/renew-self increment=1h`를 실행하거나 아래 셸 명령을 쓴다. 두 방법 모두 T의 수명을 한 시간 연장해 달라고 요청한다. 웹에서 갱신했다면 아래 명령을 건너뛰고 응답의 `auth.lease_duration`과 다음 단락의 상한을 비교한다. 7절의 사용 횟수 실습은 셸에서 진행한다. 2회용 토큰으로 웹에 로그인하면 화면이 추가로 보내는 요청 때문에 횟수가 먼저 소진될 수 있다.

아래 응답에서 `lease_duration`을 찾는다. 요청에 적은 1시간보다 짧다. 발급 때 정한 20분 한도까지 남은 시간만 받았기 때문이다.

![1시간 갱신 요청 뒤 제한된 lease_duration과 renewable이 나온 응답](../assets/screenshots/03-token-renew.png)

TTL이 끝난 토큰은 자동으로 폐기된다. 갱신(renew)은 지금부터 사용할 시간을 다시 요청하는 동작이지만, 만료된 토큰을 되살리지는 못한다. T가 아직 유효할 때 같은 셸에서 실행한다.

```sh
BAO_TOKEN=$T bao token renew -increment=1h
```

`token renew`에 대상 토큰 인수를 따로 주지 않았으므로 이번 명령에 사용한 자기 토큰 T를 갱신한다. `-increment=1h`는 갱신에서 요청할 TTL이다. 무조건 남은 시간에 한 시간을 더하겠다는 보장은 아니다. T에는 발급 후 20분이라는 상한이 있어 다음과 같은 경고가 나온다.

```text
WARNING! The following warnings were returned from OpenBao:

  * TTL of "1h" exceeded the effective max_ttl of "20m"; TTL value is capped
  accordingly
```

요청한 한 시간 대신 남은 상한까지의 시간만 허용된다. 토큰을 만든 직후에는 경고의 한도가 `20m`, 시간이 지나면 `19m57s`처럼 줄어들 수 있다. 갱신 결과의 실제 TTL을 읽어 얼마를 허용받았는지 확인한다. 이 경고는 갱신 전체가 실패했다는 의미와 다르다. 갱신 응답에는 토큰 문자열도 나오므로 화면을 공유할 때 주의한다.

시간이 다 지나 폐기되는 경우는 별도의 짧은 토큰 S로 본다.

```sh
S=$(bao token create -policy=app-read -ttl=10s -field=token)
sleep 12
BAO_TOKEN=$S bao token lookup
```

접두사가 없는 첫 줄은 root가 10초짜리 토큰을 만든다. `sleep 12`는 12초 동안 기다리고, 마지막 줄은 S 자신의 정보 조회다. 이미 수명이 끝났으므로 `permission denied`로 실패한다. 만료된 토큰은 존재하지 않는 토큰과 같은 거부를 받을 수 있으므로 오류 문자열만으로 원인을 하나로 단정하지 않는다.

<details>
<summary>10초짜리 토큰의 만료 전후 비교</summary>

웹에서 같은 변화를 보려면 관리자 Console에서 `write auth/token/create policies=app-read ttl=10s`로 발급한다. 새 비공개 창에 이 토큰으로 바로 로그인해 `read auth/token/lookup-self`를 실행하고 10초 뒤 다시 실행한다. 첫 조회의 `ttl`과 같은 명령이 나중에 받은 403을 비교한다.

![10초짜리 토큰이 만료되기 전의 자기 조회](../assets/screenshots/03-short-ttl.png)

![같은 토큰의 수명이 끝난 뒤 거부된 자기 조회](../assets/screenshots/03-ttl-expired.png)

</details>

갱신 한도와 옵션의 의미는 [공식 token renew 설명](https://openbao.org/docs/commands/token/renew/)에서도 확인할 수 있다.

## 7. period 토큰과 사용 횟수 제한

**period 토큰**은 유효한 동안 갱신할 때마다 정해진 기간만큼 TTL이 다시 채워진다. `explicit_max_ttl`을 따로 주지 않았다면 갱신을 계속하는 동안 유지할 수 있다. 다만 **갱신이 자동으로 실행되는 옵션은 아니다**. 서비스나 Agent가 만료 전에 갱신해야 한다.

<details>
<summary>웹에서 period 토큰 발급하기</summary>

웹에서 발급할 때는 관리자 Console에 `write auth/token/create policies=app-read period=30s`를 입력한다. 그 응답의 토큰으로 아래 PT 실습을 이어가려면 셸에서 `IFS= read -rs PT`로 받아 첫 발급 줄을 건너뛴다.

![관리자 콘솔에서 period 30초로 토큰을 발급한 결과](../assets/screenshots/03-period.png)

</details>

root로 period 토큰 PT를 발급하고 PT 자신의 정보 중 시간 항목만 본다. 30초짜리 실험이므로 생성과 조회를 이어서 실행한다.

```sh
PT=$(bao token create -policy=app-read -period=30s -field=token)
BAO_TOKEN=$PT bao token lookup | grep -E "^(period|ttl|explicit_max_ttl) "
```

`|`는 앞 명령의 출력을 뒤 명령으로 넘기는 파이프다. `grep -E`는 확장 정규식으로 원하는 줄을 고른다. 여기서 `^`는 줄 처음, 괄호와 `|`는 세 필드명 중 하나, 끝의 공백은 필드명 뒤의 공백을 뜻한다.

```text
explicit_max_ttl    0s
period              30s
ttl                 30s
```

TTL은 조회 시간만큼 줄어들 수 있다. `explicit_max_ttl 0s`는 이미 만료됐다는 표시가 아니라 별도의 명시적 최대 수명을 설정하지 않았다는 뜻이다. 원한다면 다음 보충 실습으로 갱신 전후를 비교한다. 아래 줄은 PT를 만든 직후 이어서 실행한다.

```sh
sleep 5
BAO_TOKEN=$PT bao token lookup | grep -E "^(period|ttl|explicit_max_ttl) "
BAO_TOKEN=$PT bao token renew
BAO_TOKEN=$PT bao token lookup | grep -E "^(period|ttl|explicit_max_ttl) "
```

관찰할 것은 정확한 초 숫자보다 `ttl`의 감소와 갱신 후 period에 가까운 회복이다. 중간에 책을 읽느라 30초가 지나 갱신까지 실패했다면 새 PT를 발급해 비교한다. 만료 후 갱신으로 복원되는 실험은 아니다. period 토큰 발급에는 관리자 권한이 필요하며 여기서는 root로 발급했다.

이번에는 시간 대신 사용 횟수를 제한한다. 새 토큰 U를 발급한 다음 아래 세 조회 사이에 다른 U 요청을 끼워 넣지 않는다.

<details>
<summary>2회용 토큰을 웹에서 발급하고 셸에서 시험하기</summary>

사용 횟수 제한도 관리자 창에서 `write auth/token/create policies=app-read num_uses=2`로 지정할 수 있다. 이 경로를 택했다면 셸에서 `IFS= read -rs U`로 토큰을 받아 아래 세 조회만 차례로 실행한다. 웹 로그인 요청 자체도 횟수를 쓸 수 있다.

![발급 요청의 num_uses=2와 제한 토큰 응답](../assets/screenshots/03-use-limit.png)

</details>

```sh
U=$(bao token create -policy=app-read -use-limit=2 -field=token)
BAO_TOKEN=$U bao kv get -field=password secret/app/db
BAO_TOKEN=$U bao kv get -field=password secret/app/db
BAO_TOKEN=$U bao kv get -field=password secret/app/db
```

`-use-limit=2`는 토큰 사용 횟수 제한이다. 이 예제는 두 번 값을 읽고 세 번째는 `permission denied`로 실패한다. 확인용 자기 조회도 토큰 사용에 영향을 줄 수 있으므로 적힌 순서대로 진행한다. 사용 제한은 API 요청을 기준으로 이해하며, 모든 CLI 명령이 내부 API를 꼭 한 번씩만 호출한다고 일반화하지 않는다.

## 8. 폐기

**부모와 자식 토큰**

지금까지 `token create`로 발급한 토큰은 발급 요청에 사용한 토큰을 부모로 갖는다. 기본 부모·자식 관계에서 부모를 폐기하면 자식도 함께 폐기된다. 이를 보려면 자식 발급을 허용하는 부모가 필요하다.

[policies/token-create.hcl](policies/token-create.hcl)의 내용은 다음과 같다.

```hcl
path "auth/token/create" {
  capabilities = ["update"]
}
```

토큰 발급 API 경로지만 이 API가 요구하는 capability는 `update`다. 이름이 create라는 이유로 capability를 `create`로 바꾸지 않는다.

같은 컨테이너 셸에서 root로 정책을 등록하고 부모를 만든다.

```sh
bao policy write token-create /policies/token-create.hcl
PARENT=$(bao token create -policy=app-read -policy=token-create -field=token)
```

`-policy`를 두 번 쓰면 두 정책이 함께 붙는다. PARENT에는 app-read와 자식 발급 권한이 있고 default도 기본으로 붙는다. 그다음 줄만 PARENT로 인증해 자식을 만든다.

```sh
CHILD=$(BAO_TOKEN=$PARENT bao token create -policy=app-read -field=token)
```

CHILD에는 부모가 가진 정책 중 app-read를 선택했다. 비root 부모가 임의의 더 강한 정책을 자식에게 붙이는 예제가 아니다. 이제 root로 부모를 폐기한 뒤 CHILD의 자기 조회를 시도한다.

```sh
bao token revoke $PARENT
BAO_TOKEN=$CHILD bao token lookup
```

마지막 조회는 `permission denied`로 실패한다. 부모 폐기가 자식까지 영향을 준 결과다. root로 만든 일반 자식도 기본 부모 관계를 따르므로 운영에서 root 토큰을 폐기할 때 이 관계를 고려해야 한다.

<details>
<summary>부모를 폐기하면 자식 창에서 무엇이 달라질까?</summary>

웹에서 비교할 때도 창마다 로그인한 토큰을 구별한다. 부모 토큰으로 로그인한 창에서 `write auth/token/create policies=app-read`로 자식을 발급한다. 자식은 별도 브라우저 프로필에 로그인해 둔다. root 창에서 `write auth/token/revoke token=부모_토큰`의 자리표시자를 실제 값으로 바꿔 실행한 뒤, 자식 창에서 `read auth/token/lookup-self`를 시도한다. 셸에서 이미 폐기했다면 사진으로 결과를 비교한다.

![부모 세션이 app-read 자식 토큰을 발급한 결과](../assets/screenshots/03-child-issue.png)

![관리자가 부모 토큰을 폐기한 요청과 응답](../assets/screenshots/03-parent-revoke.png)

![부모 폐기 후 자식 토큰의 자기 조회가 403으로 거부된 결과](../assets/screenshots/03-child-refused.png)

</details>

부모와 수명을 묶지 않으려면 `token create`의 `-orphan` 옵션으로 부모 없는 토큰을 만드는 방법이 있다. 이 옵션에는 관리자 권한이 필요하다. 제한 토큰 누구나 사용할 수 있는 옵션으로 받아들이지 않는다. 다른 인증 방식에서 로그인해 받는 토큰의 관계도 `token create`와 구별하며 [공식 토큰 개념](https://openbao.org/docs/concepts/tokens/)을 참고한다.

**accessor로 토큰 관리하기**

accessor는 토큰을 관리할 때 사용하는 별도 식별자다. 여기서는 조회·폐기에 사용한다. accessor만으로 비밀 조회 요청을 인증할 수는 없으며 관리 요청에도 적절한 권한이 필요하다. 기록에 토큰 원문 대신 accessor를 남기면 토큰 문자열의 불필요한 노출을 줄일 수 있다.

```sh
bao token create -policy=app-read -format=json | grep '"accessor"'
```

이 줄은 root로 새 토큰을 만들고 `-format=json`으로 응답을 출력한 뒤 accessor가 든 줄만 고른다. JSON을 완전히 파싱하는 절차가 아니라 화면에서 관리용 식별자를 찾는 예다. 출력값에서 따옴표와 쉼표를 제외한 accessor 문자열을 사용한다.

다음 `<accessor>` 전체를 방금 값으로 바꾼다. **꺾쇠는 입력하지 않는다.** 문자 그대로 복사하면 sh가 꺾쇠를 파일 리다이렉션으로 해석할 수 있다. 두 명령은 로그인 파일의 root 토큰으로 실행한다.

```sh
bao token lookup -accessor <accessor>
bao token revoke -accessor <accessor>
```

`-accessor`는 뒤의 식별자를 토큰 원문 대신 accessor로 해석하게 한다. 첫 명령으로 관리 대상을 조회하고 두 번째로 그 토큰을 폐기한다.

<details>
<summary>토큰 원문 없이 조회·폐기하기</summary>

웹에서는 관리자 Console에서 `write auth/token/lookup-accessor accessor=받은_accessor`와 `write auth/token/revoke-accessor accessor=받은_accessor`를 차례로 실행한다. 자리표시자에는 방금 만든 실습 토큰의 accessor를 넣는다. 폐기는 웹이나 셸 중 한 곳에서 한 번만 한다.

![accessor로 관리 대상 토큰의 정보를 조회한 결과](../assets/screenshots/03-accessor-lookup.png)

![관리자가 accessor를 지정해 토큰을 폐기한 결과](../assets/screenshots/03-accessor-revoke.png)

</details>

**서비스가 자기 토큰 회수하기**

이번에는 자기 회수를 관찰할 새 토큰 R을 root로 만든다.

```sh
R=$(bao token create -policy=app-read -field=token)
BAO_TOKEN=$R bao token revoke -self
BAO_TOKEN=$R bao token lookup
```

`-self`는 명령에 사용하는 자기 토큰을 폐기한다. R에는 default 정책이 있어 이 동작이 허용된다. `Success! Revoked token (if it existed)` 뒤의 조회가 `permission denied`로 실패하면 폐기 후 사용할 수 없는 상태와 대응한다.

05장에서는 일회성 Agent를 실행하는 **래퍼 스크립트**가 sink에 남긴 토큰으로 이 명령을 호출한다. Agent 프로세스가 끝나는 일과 서버 토큰을 회수하는 일은 별개다.

**웹 세션에서 자기 토큰을 회수하려면** T를 쓰던 시크릿 창에서 먼저 `read auth/token/lookup-self`로 정책에 `app-read`가 있는지 확인한다. T의 TTL이 남아 있으면 `write -f auth/token/revoke-self`를 실행한다. 이어서 셸에서 `BAO_TOKEN=$T bao token lookup`이 거부되면 웹에서 폐기한 효력이 셸에도 적용된 것이다. 이 명령은 현재 로그인한 토큰 자체를 폐기하므로 관리자 root 창에서는 실행하지 않는다.

같은 창에서 이어서 `read secret/data/app/db`를 실행해 본다. 조금 전까지 읽을 수 있던 경로에서 403이 돌아온다.

![제한 세션의 revoke-self 성공 응답](../assets/screenshots/03-self-revoke.png)

![자기 토큰 폐기 뒤 동일한 KV 경로 조회가 거부된 응답](../assets/screenshots/03-after-revoke.png)

## 9. 정리

컨테이너 셸을 나와 호스트 PowerShell에서 이 장을 정리한다.

```sh
exit
```

웹을 함께 썼다면 브라우저의 실습 창을 닫고, 03장 폴더의 PowerShell에서 웹 접속 서비스를 먼저 제거한다. 공개 포트만 닫고 학습을 이어갈 때도 여기까지만 실행하면 된다.

```powershell
docker compose -f compose.yaml -f ../compose.web-dev.yaml rm -s -f web-ui
Remove-Item Env:OPENBAO_STUDY_UI_PORT -ErrorAction SilentlyContinue
```

dev 서버의 실습 데이터까지 지우고 장을 마칠 때 아래 명령을 실행한다.

```powershell
docker compose down -v
cd ..
```

이 장은 dev 서버이므로 서버가 종료되면 저장 데이터와 남은 토큰 정보도 사라진다. `-v`를 포함한 정리는 이 Compose의 컨테이너·네트워크·볼륨을 대상으로 하며 호스트 정책 파일이나 공용 이미지를 지우지 않는다. [00장의 정리 방법](../00-setup/README.md#5-정리-방법)으로 이번 장의 자원만 확인한다. 다음 AppRole 장은 새 서버에서 시작한다.

## 10. 확인 질문

답을 먼저 생각한 뒤 해설을 펼친다.

1. KV v2 값을 읽는 정책에 `secret/app/*`만 적으면 어떻게 되는가?

<details>
<summary>해설</summary>

그 규칙은 실제 값 조회 API 경로인 `secret/data/app/*`와 맞지 않는다. 다른 정책의 허용이 없다면 조회가 거부된다. CLI가 data/를 생략해 보여 준다고 정책 경로에서도 생략하면 안 된다. 이번에는 app-read가 비밀 읽기를, default가 자기 토큰 관리를 각각 허용했다.

</details>

2. TTL, 최대 TTL, period는 각각 무엇을 제한하는가?

<details>
<summary>해설</summary>

TTL은 현재 토큰의 남은 수명이다. 갱신하면 다시 시간을 요청할 수 있지만 최대 수명 상한을 넘을 수 없다. 이 장의 explicit 최대 TTL은 발급 시각에서 20분이라는 한도다. period 토큰은 만료 전에 갱신할 때마다 period만큼 수명이 다시 채워지며, 명시적 최대 TTL을 따로 주면 그 한도도 따른다. period 설정만으로 자동 갱신되는 것은 아니다.

</details>

3. 부모 토큰을 폐기했는데 계속 살아 있어야 하는 토큰은 어떻게 만드는가?

<details>
<summary>해설</summary>

부모가 없는 orphan 토큰을 사용하는 방법이 있다. `token create -orphan`에는 관리자 권한이 필요하며, 그런 토큰도 자기 TTL·사용 제한·명시적 폐기 조건에서는 벗어나지 않는다. 부모를 폐기해도 유지해야 하는 이유와 별도 회수 방법을 함께 정해야 한다.

</details>

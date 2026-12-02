# 04. AppRole로 서비스 인증하기

03장에서는 운영자가 토큰을 직접 만들어 권한과 수명을 정했다. 이번에는 서비스가 스스로 로그인해 필요한 토큰을 받게 한다. 서버에서 돌아가는 서비스에는 매번 토큰을 입력해 줄 사람이 없기 때문이다.

이 장에서는 AppRole 역할을 만들고 role-id와 secret-id로 로그인한다. 발급받은 토큰으로 비밀을 읽고, secret-id를 전달하는 응답 래핑과 자격증명 폐기까지 다룬다. [03장](../03-policies-and-tokens/README.md)의 정책·토큰·TTL을 전제로 하지만 실습은 OpenBao 2.7.2 dev 서버에서 새로 시작한다. 이전 장의 서버·토큰·변수는 사용하지 않는다. 05장의 Agent는 여기서 배운 로그인 과정을 파일 기반으로 자동화한다.

## 1. 알아 둘 개념

AppRole은 **서비스가 로그인해 토큰을 발급받는 인증 방식**이다. 먼저 운영자가 역할을 만들고 그 역할에 정책과 수명 조건을 지정한다. 서비스는 다음 두 값을 로그인 API에 제출한다.

| 값 | 성격 | 다루는 방법 |
| --- | --- | --- |
| `role_id` | 역할의 식별자. 사용자 이름에 가깝다 | 그 값 하나만으로 로그인하지는 않지만 함부로 공개하지 않고 설치 설정에 둔다 |
| `secret_id` | 로그인할 때 쓰는 비밀. 비밀번호에 가깝다 | 짧은 수명과 사용 횟수를 정해 필요할 때 발급한다 |

문서에서 role-id·secret-id라고 부르는 값의 API 필드명은 밑줄을 쓴 `role_id`·`secret_id`다. 조회 경로의 끝에는 `/role-id`·`/secret-id`처럼 하이픈이 들어간다. 명령의 경로와 필드 이름을 서로 바꿔 쓰지 않는다.

로그인에 성공하면 역할에 정한 정책과 TTL을 가진 **앱 토큰**을 받는다. 흐름은 `role-id + secret-id → AppRole 로그인 → 앱 토큰 → 비밀값 조회`다. secret-id를 비밀 조회의 `BAO_TOKEN`으로 보내지 않는다.

새 secret-id는 발급할 때마다 다른 값이 나오며 `secret_id_accessor`라는 관리용 식별자도 가진다. 03장의 토큰 accessor와 비슷하게 조회·폐기에 쓰지만 관리 대상은 다르다. token accessor는 토큰을, secret-id accessor는 secret-id를 가리키므로 서로 바꿔 쓸 수 없다.

**응답 래핑(response wrapping)**은 서버가 원래 응답을 잠시 보관하고, 대신 1회용 래핑 토큰을 돌려주는 기능이다. 수신자는 그 토큰으로 서버에 unwrap을 요청해 원래 응답을 꺼낸다. 비밀이 토큰 문자열 안에 들어 있어 오프라인에서 디코딩하는 방식은 아니다.

먼저 누군가 래핑을 풀면 수신자는 같은 토큰을 다시 풀 수 없다. 그래서 예상하지 못한 소비를 의심할 수 있다. 다만 만료·잘못된 값 등으로도 실패하므로 **unwrap 오류만으로 가로채기를 확정하지는 않는다**. 6절에서 정상 소비와 재사용 실패를 비교한다.

![role-id는 식별자, 래핑 토큰은 unwrap 때 한 번, secret-id는 로그인 때 한 번 쓰이고 이후 앱 토큰으로 값을 읽는 전달 순서](../assets/diagrams/ch04-credentials.png)

한 번 푸는 래핑과 한 번 로그인하는 secret-id는 서로 다른 자료다. 각 수명은 해당 자료를 발급한 때부터 시작한다. 아래 실습에서 만드는 역할·래핑 조건을 순서도로 풀었으며 실제 전달 기록은 아니다. [그림을 크게 읽는 HTML](../assets/diagrams/ch04-credentials.html)

## 2. 준비

호스트 PowerShell의 저장소 루트에서 이 장 폴더로 들어가 서버를 시작한다.

```powershell
cd 04-approle
docker compose up -d
docker compose logs bao
```

[compose.yaml](compose.yaml)은 root 토큰을 `root`로 고정한 dev 서버와 읽기 전용 정책 폴더를 준비한다. 로그에서 `Root Token: root`와 dev 모드 메시지를 확인한다. 서버가 종료됐다면 로그의 오류를 먼저 확인한다.

**웹 UI도 사용할 때만** 같은 PowerShell의 `04-approle` 폴더에서 아래 두 줄을 실행한다. `web-ui`는 브라우저의 요청을 지금 띄운 `bao:8200`으로 전달하는 nginx 서비스다. 두 화면에서 같은 역할·토큰·KV 버전을 다룬다. [UI용 Compose 파일](../compose.web-dev.yaml)

```powershell
$env:OPENBAO_STUDY_UI_PORT = '18204'
docker compose -f compose.yaml -f ../compose.web-dev.yaml up -d --no-deps web-ui
```

[04장 웹 UI](http://127.0.0.1:18204/ui/)에서 **Method**를 **Token**으로 고르고 **Token** 칸에 `root`를 넣어 **Sign In**을 누른다. 이후 **웹 콘솔**은 왼쪽 위 터미널 모양의 **Console** 버튼으로 연다. 여기에 적는 명령은 한 줄씩 Enter로 실행한다. `$변수`, `$(...)`, 파일 리다이렉션은 컨테이너 셸에서 쓴다.

UI 사용 여부와 관계없이 호스트에서 컨테이너 셸을 연다.

```powershell
docker compose exec bao sh
```

이후 8절까지 같은 `bao` 컨테이너의 sh를 사용한다. 우선 운영자 역할로 로그인해 가짜 비밀과 정책을 준비한다.

<details>
<summary>앱이 읽을 값과 정책을 웹에서 준비하기</summary>

root 창에서 **Secrets Engines → secret/ → Create secret**으로 `app/db`에 아래 예제의 두 필드를 저장한다. 이어서 **Policies → ACL Policies → Create ACL policy**에서 이름을 `app-read`로 입력하고 [이 장의 정책](policies/app-read.hcl)을 붙여 넣어 저장한다. 이 경로를 택했다면 아래 셸에서는 로그인만 한다.

![앱이 읽을 값 두 개를 app/db에 넣는 양식](../assets/screenshots/01-create-kv.png)

![앱에 붙일 app-read 정책 등록 양식](../assets/screenshots/03-create-policy.png)

</details>

```sh
bao login root
bao kv put secret/app/db username=app password=not-a-real-secret-v1
bao policy write app-read /policies/app-read.hcl
```

[policies/app-read.hcl](policies/app-read.hcl)은 `secret/data/app/*`를 읽도록 허용한다. 호스트의 `policies` 폴더가 컨테이너 `/policies`에 `:ro`로 연결되어 있고, `policy write`가 그 파일을 서버에 `app-read`라는 이름으로 등록한다.

지금부터는 한 셸에서 운영자와 서비스의 행동을 번갈아 흉내 낸다. CLI 로그인 파일에는 계속 운영자 root 토큰이 남아 있다. 서비스 요청에서만 `BAO_TOKEN=...`을 명령 앞에 붙여 앱 토큰으로 전환한다.

## 3. AppRole 역할 만들기

먼저 운영자로 인증 방식을 서버의 경로에 연결한다. 이 작업을 **마운트**라고 한다. 아래 표에서 활성화는 한쪽에서만 하고 목록은 양쪽에서 확인해도 된다.

| 작업 | 웹 UI (root) | 컨테이너 sh (root) |
| --- | --- | --- |
| AppRole 활성화 | **Access → Authentication methods → Enable new method → AppRole → Next**. **Path**를 기본값 `approle`로 두고 **Enable Method**를 누른다 | `bao auth enable approle` |
| 마운트 확인 | **Access → Authentication methods** 목록에서 `approle/`을 찾는다 | `bao auth list`의 Path 열에서 `approle/`을 찾는다 |

<details>
<summary>AppRole 선택과 마운트 양식 보기</summary>

처음 켜는 경우 **AppRole → Next**를 눌러 다음 화면의 **Path**를 확인한다. 기본값 `approle`을 써야 이후 명령의 경로와 맞는다.

![인증 방식 중 AppRole을 선택한 화면](../assets/screenshots/04-select-approle.png)

![Path에 approle이 들어간 마운트 양식](../assets/screenshots/04-enable-approle.png)

</details>

![04장 인증 방식 목록에 approle/이 보인다. 이 단계에서 활성화한 것은 인증 방식이며 역할 app은 다음 단계에서 만든다.](../assets/screenshots/04-auth-methods.png)

마운트가 이미 보이면 활성화를 건너뛴다. 이제 `auth/approle/` 아래에 서비스가 사용할 역할 `app`을 만든다. 마운트 화면의 **Method Options**에 있는 TTL은 인증 방식 전체에 적용하는 설정이다. 이 실습의 15분·10분은 아래처럼 **역할**에 지정한다. 웹 콘솔과 sh 중 한쪽의 쓰기 명령만 실행한다.

**웹 콘솔**

```openbao-console
write auth/approle/role/app token_policies=app-read token_ttl=15m token_max_ttl=15m secret_id_ttl=10m secret_id_num_uses=1
```

**컨테이너 sh**

```sh
bao write auth/approle/role/app \
    token_policies=app-read \
    token_ttl=15m \
    token_max_ttl=15m \
    secret_id_ttl=10m \
    secret_id_num_uses=1
```

`bao write`는 지정한 API 경로로 필드를 보내 설정하거나 작업을 요청하는 일반 명령이다. KV 비밀만 저장하는 `bao kv put`과 구별한다. 줄 끝 `\`는 sh에서 같은 명령이 다음 줄에 이어진다는 뜻이다. 역슬래시 뒤에 공백이나 주석을 붙이지 않고 마지막 줄에는 쓰지 않는다. 이 명령은 PowerShell이 아닌 컨테이너 sh에서 실행한다.

| 설정 | 뜻 |
| --- | --- |
| `token_policies=app-read` | 로그인에 성공해 받을 토큰에 app-read 정책을 붙인다 |
| `token_ttl=15m` | 로그인에서 토큰을 발급받을 때 초기 수명을 15분으로 요청한다 |
| `token_max_ttl=15m` | 그 토큰을 갱신하더라도 발급 후 최대 15분까지 사용하도록 제한한다 |
| `secret_id_ttl=10m` | secret-id 발급 후 로그인에 사용할 수 있는 시간을 10분으로 정한다 |
| `secret_id_num_uses=1` | 그 secret-id로 성공할 수 있는 로그인을 1회로 제한한다 |

secret-id의 10분은 **secret-id를 발급할 때**, 앱 토큰의 15분은 **로그인에 성공해 토큰을 받을 때** 시작한다. secret-id가 한 번 쓰여 소모되어도 이미 받은 앱 토큰이 즉시 폐기되지는 않는다. 로그인 자격과 로그인 결과의 수명이 서로 다르다.

역할을 다시 저장할 필요 없이 웹 콘솔의 `read auth/approle/role/app` 또는 sh의 `bao read auth/approle/role/app`으로 설정을 읽는다. 웹 콘솔의 API 응답에서 `token_ttl`과 `token_max_ttl`은 각각 900초, `secret_id_ttl`은 600초, `secret_id_num_uses`는 1이다.

역할을 쓴 다음 읽어 보면 토큰의 수명과 secret-id의 수명이 따로 나온다. 특히 `secret_id_num_uses`가 1인지 확인한다.

![역할 app 설정 저장에 성공한 웹 콘솔](../assets/screenshots/04-role-write.png)

![역할 app에 저장된 정책과 TTL 및 사용 횟수](../assets/screenshots/04-role-read.png)

## 4. role-id와 secret-id 받기

4~5절은 **웹 콘솔 또는 컨테이너 sh 한쪽을 골라 로그인까지** 이어서 진행한다. role-id는 다시 읽어도 같은 값이지만, secret-id 발급 명령은 실행할 때마다 유효한 비밀을 하나 더 만든다.

| 작업 | 웹 콘솔 | 컨테이너 sh |
| --- | --- | --- |
| 역할 식별자 읽기 | `read auth/approle/role/app/role-id` 결과의 `role_id`를 다음 절에 쓴다 | `ROLE_ID=$(bao read -field=role_id auth/approle/role/app/role-id)` |
| 로그인용 비밀 1개 발급 | `write -f auth/approle/role/app/secret-id` 결과의 `secret_id`를 쓴다. 함께 보이는 `secret_id_accessor`는 관리용이다 | `SECRET_ID=$(bao write -f -field=secret_id auth/approle/role/app/secret-id)` |

`-f`는 보낼 필드 없이 발급 요청을 보낸다. sh에서 `-field`와 `$(...)`를 함께 쓰면 결과 중 필요한 값 하나만 변수에 담는다. **이 셸을 열어 둔 채** 다음 절로 간다.

첫 요청에서 얻은 `role_id`와 두 번째 요청에서 얻은 `secret_id`를 다음 절에 쓴다. 두 번째 응답의 `secret_id_accessor`는 7절의 관리 작업에 쓴다.

![역할 식별자 role_id 조회 결과](../assets/screenshots/04-role-id.png)

![secret_id와 별도 관리용 accessor를 받은 발급 결과](../assets/screenshots/04-secret-id.png)

## 5. 로그인하고 받은 토큰 쓰기

발급 후 10분 안에 아직 쓰지 않은 secret-id로 한 번 로그인한다. 2.7.2 로그인 화면의 **Method** 목록에는 AppRole 입력 폼이 없다. 브라우저에서는 root로 열어 둔 **Console**에서 로그인 API를 호출할 수 있다.

**웹 콘솔을 골랐다면** 아래 두 자리표시자 전체를 4절에서 받은 실제 값으로 바꿔 한 줄로 실행한다. JSON 응답의 `auth.policies`에서 `app-read`와 `default`를, `auth.lease_duration`에서 900초를 확인한다. `auth.client_token`이 앱 토큰이다. 웹 콘솔에서 API를 호출해도 현재 브라우저 세션은 계속 root다.

```openbao-console
write -format=json auth/approle/login role_id=받은_role_id secret_id=받은_secret_id
```

로그인에 성공하면 응답의 `auth`에 앱 토큰과 정책이 나온다. 이 토큰으로 조회할 때는 새 창에 로그인한다. 원래 창의 로그인은 여전히 root다.

![AppRole 로그인 요청이 반환한 앱 토큰의 정책과 수명](../assets/screenshots/04-login-ok.png)

이 경로에서는 **컨테이너 sh**에서 아래 한 줄을 실행한 다음, 방금 받은 `auth.client_token` 값만 붙여 넣고 Enter를 누른다. 이후 비밀 조회와 8절의 회수에 같은 토큰을 쓴다.

```sh
IFS= read -r APP_TOKEN
```

**sh를 골랐다면** 웹 로그인과 붙여넣기를 건너뛰고, 같은 sh에서 로그인 결과의 토큰을 바로 저장한다.

```sh
APP_TOKEN=$(bao write -field=token auth/approle/login role_id="$ROLE_ID" secret_id="$SECRET_ID")
```

**두 경로 공통**으로 컨테이너 sh에서 아래 두 명령을 실행한다. 첫 줄 결과에서 `policies`에 `app-read`와 `default`가 있고 `ttl`이 15분 이하인지 확인한다. `root`가 보이면 운영자 토큰을 넣은 것이므로 앱 토큰을 다시 확인한다. 둘째 줄이 `not-a-real-secret-v1`이면 앱 토큰으로 읽기에 성공했다. `${APP_TOKEN:?앱 토큰 필요}`는 값이 비었을 때 요청을 멈춘다.

```sh
BAO_TOKEN="${APP_TOKEN:?앱 토큰 필요}" bao token lookup
BAO_TOKEN="${APP_TOKEN:?앱 토큰 필요}" bao kv get -field=password secret/app/db
```

앱 권한을 브라우저에서도 확인하려면 별도의 **비공개 창**에서 04장 UI를 열고 **Method → Token**으로 같은 앱 토큰(sh의 `token lookup` 결과 중 `id`)을 입력해 로그인한다. 웹 콘솔에서 `read auth/token/lookup-self`로 `policies`와 남은 `ttl`을, `kv-get secret/app/db`로 비밀의 `data`와 버전을 확인한다. 이 정책은 알려진 데이터 경로를 읽을 수 있지만 폴더를 나열할 권한은 없다. 운영 단계는 원래 root 창에서 계속한다.

<details>
<summary>앱 토큰으로 로그인한 창 보기</summary>

앱 토큰으로 연 창에서 정책에 `app-read`가 있고 `kv-get`이 실습 비밀번호를 반환하는지 차례로 확인한다.

![앱 토큰의 자기 조회에 표시된 policies](../assets/screenshots/04-app-policies.png)

![앱 토큰이 알고 있는 app/db 경로에서 읽은 KV 응답](../assets/screenshots/04-app-read.png)

</details>

**재사용 거부 확인.** 웹 콘솔에서는 방금 제출한 로그인 명령을 그대로 한 번 더 보낸다. sh에서는 아래처럼 기존 `APP_TOKEN`에 대입하지 않고 요청한다. 두 경우 모두 첫 로그인에서 secret-id의 사용 횟수를 다 썼으므로 `invalid role or secret ID`가 예상된다. 성공 때 받은 앱 토큰은 계속 쓸 수 있다.

```sh
bao write auth/approle/login role_id="$ROLE_ID" secret_id="$SECRET_ID"
```

같은 secret-id를 두 번째로 제출한 응답이다. 비교할 때는 성공 응답에 있던 앱 토큰과 거부된 로그인에 쓴 secret-id를 구분한다.

![1회용 secret-id 재사용에 invalid role or secret ID가 표시된 화면](../assets/screenshots/04-login-refused.png)

첫 로그인부터 `invalid role or secret ID`라면 두 번째 시도에서 의도한 실패와 구별한다. secret-id의 만료·소비·폐기 여부와 역할 식별자를 확인하고 새 secret-id를 발급한다. 같은 실패 값으로 반복 로그인하지 않는다.

## 6. 응답 래핑으로 secret-id 전달하기

이번에는 운영자가 새 secret-id를 발급하고 수신자가 서버에서 딱 한 번 꺼내 본다. 아래 두 경로 중 **하나만** 따라간다. 양쪽 모두 secret-id 발급 시 응답을 2분 동안 래핑한다. 안에 든 secret-id의 수명 10분도 발급 시점에 시작하므로 나중에 풀어도 10분이 새로 주어지지 않는다.

**웹 UI에서 발급하고 수신하기**

1. root 웹 콘솔에 `write -wrap-ttl=2m -f auth/approle/role/app/secret-id`를 입력한다. 결과의 `token`을 복사한다. 이 값은 secret-id가 담긴 응답을 꺼낼 래핑 토큰이다.
2. **Tools → Lookup**에서 **Wrapped token**에 그 토큰을 붙여 넣고 **Lookup token**을 누른다. **Creation path**가 `auth/approle/role/app/secret-id`인지, **Creation TTL**이 발급 시 지정한 2분(120초)인지 확인한다. 조회만으로 토큰이 소비되지는 않는다.
3. 발급 후 2분 안에 **Tools → Unwrap**에서 같은 토큰을 **Wrapped token**에 넣고 **Unwrap data**를 한 번 누른다. **Data**에 `secret_id`와 `secret_id_accessor`가 나오면 수신이 끝났다. 여기서 sh의 첫 unwrap까지 실행하면 이미 사용한 토큰을 다시 풀게 된다.

<details>
<summary>발급 → Lookup → Unwrap 화면 따라가기</summary>

먼저 발급 응답의 래핑 토큰으로 **Lookup**을 한다. 받은 경로와 TTL을 확인했으면 같은 토큰을 **Unwrap**에 넣는다. **Data**에서 로그인에 쓸 `secret_id`를 찾는다.

![래핑 TTL을 붙여 secret-id 응답을 발급받은 웹 콘솔](../assets/screenshots/04-wrap.png)

![Lookup으로 확인한 Creation path와 Creation TTL](../assets/screenshots/04-wrap-lookup.png)

![Wrapped token 입력란과 Unwrap data 버튼](../assets/screenshots/04-unwrap-form.png)

![Unwrap이 성공한 뒤 Data에 표시된 secret_id와 accessor](../assets/screenshots/04-unwrap-data.png)

</details>

**컨테이너 sh에서 발급하고 수신하기**

```sh
WRAP=$(bao write -wrap-ttl=2m -field=wrapping_token -f auth/approle/role/app/secret-id)
bao write sys/wrapping/lookup token="$WRAP"
```

`creation_path`가 `auth/approle/role/app/secret-id`, `creation_ttl`이 `2m`인지 확인한다. 후자는 생성 시 정한 수명이다. 발급 후 2분 안에 아래 명령으로 원래 응답의 `secret_id`와 `secret_id_accessor`를 꺼낸다.

```sh
bao unwrap "$WRAP"
```

첫 unwrap은 래핑 토큰만 소비한다. 안에 있던 secret-id는 아직 로그인에 쓸 수 있다. **재사용 거부**를 보려면 UI에서는 **Back**으로 돌아가 같은 토큰을 다시 제출하고, sh를 골랐다면 같은 unwrap 명령을 다시 실행한다. 다음은 CLI의 오류 예다.

같은 래핑 토큰을 다시 제출하면 앞서 본 **Data** 대신 오류가 나온다.

![이미 소비한 래핑 토큰으로 두 번째 Unwrap을 요청한 오류 화면](../assets/screenshots/04-unwrap-refused.png)

```text
* wrapping token is not valid or does not exist
```

이번에는 앞에서 직접 한 번 풀었으므로 실패 원인이 분명하다. 하지만 실제 수신자의 첫 시도에서 이 오류가 나왔다면 아래를 확인한다.

- 발급 후 2분이 지나 만료됐는가?
- 자동 처리나 다른 작업자가 이미 같은 토큰을 사용했는가?
- 잘못된 토큰을 복사했거나 다른 서버로 요청했는가?
- 예상하지 못한 누군가가 먼저 소비했을 가능성이 있는가?

오류 하나로 가로채기를 확정하지 않는다. 수신자가 값을 받지 못했고 소비 경위를 설명할 수 없다면 발급 담당자와 해당 자격증명을 확인하고, 의심되는 secret-id는 폐기한 뒤 새로 발급해 전달한다. 다른 서비스가 쓰는 secret-id까지 일괄 폐기하는 것은 이 실습의 대응이 아니다. 래핑의 목적과 별도 TTL은 [공식 응답 래핑 설명](https://openbao.org/docs/concepts/response-wrapping/)을 참고한다.

## 7. secret-id 목록 보기와 폐기

운영자는 accessor로 발급 내역을 관리한다. 아래 셸 실습을 택하면 2절의 컨테이너 sh에서 root로 역할 식별자를 변수에 담고 목록을 조회한다. 웹으로 이어갈 때는 바로 아래의 화면 설명을 펼친다.

<details>
<summary>웹에서 secret-id의 accessor 조회·폐기하기</summary>

웹으로 계속하려면 root Console에서 `write -f auth/approle/role/app/secret-id`로 새 자격을 하나 발급하고 그 응답의 `secret_id_accessor`를 보관한다. `list auth/approle/role/app/secret-id`로 목록을 연 뒤 아래 두 명령의 자리표시자를 그 accessor로 바꾼다. 다른 항목을 폐기하지 않도록 **lookup**의 TTL과 사용 횟수를 먼저 확인한다. 웹에서 폐기했다면 셸에서 같은 작업을 반복하지 않는다.

```openbao-console
write auth/approle/role/app/secret-id-accessor/lookup secret_id_accessor=받은_accessor
```

```openbao-console
write auth/approle/role/app/secret-id-accessor/destroy secret_id_accessor=받은_accessor
```

![해당 역할의 secret-id accessor 목록](../assets/screenshots/04-accessors.png)

![지정한 accessor로 확인한 secret-id의 수명과 남은 사용 한도](../assets/screenshots/04-accessor-detail.png)

![지정한 accessor에 해당하는 secret-id의 폐기 성공 응답](../assets/screenshots/04-accessor-destroy.png)

</details>

```sh
ROLE_ID=$(bao read -field=role_id auth/approle/role/app/role-id)
bao list auth/approle/role/app/secret-id
```

`bao list`의 결과에는 accessor들이 나온다. 5절에서 로그인에 쓴 1회용 secret-id는 목록에서 빠진다. 6절에서 unwrap만 한 secret-id는 아직 로그인에 쓰지 않았으므로 만료 전까지 남을 수 있다.

폐기 대상으로 삼을 새 secret-id를 하나 발급하고 JSON 형식으로 본다.

```sh
bao write -f -format=json auth/approle/role/app/secret-id
```

`-format=json`은 표 대신 JSON 응답을 출력한다. 다음 두 줄의 따옴표 안을 방금 받은 한 쌍의 값으로 바꿔 실행한다. JSON의 따옴표·쉼표는 복사하지 않는다.

```sh
DESTROY_ACCESSOR='받은_secret_id_accessor'
DESTROY_SECRET_ID='같은_응답의_secret_id'
```

먼저 관리 대상으로 고른 secret-id를 조회한다.

```sh
bao write auth/approle/role/app/secret-id-accessor/lookup secret_id_accessor="$DESTROY_ACCESSOR"
```

`lookup` 응답의 `expiration_time`, `secret_id_num_uses`, `secret_id_ttl`을 읽는다. 해당 자격의 만료 시각과 사용 제한을 보는 것이지 앱 토큰의 TTL을 보는 것은 아니다. 이 API는 식별자를 입력 필드로 받아 조회하므로 일반 `bao read` 대신 `bao write`를 사용한다.

다음으로 같은 accessor가 가리키는 secret-id를 폐기한다.

```sh
bao write auth/approle/role/app/secret-id-accessor/destroy secret_id_accessor="$DESTROY_ACCESSOR"
```

폐기한 secret-id 원문으로 로그인을 시도한다. 실패를 확인하려는 요청이다.

```sh
bao write auth/approle/login role_id="$ROLE_ID" secret_id="$DESTROY_SECRET_ID"
```

`invalid role or secret ID`가 나오면 폐기 후 로그인에 사용할 수 없는 상태와 대응한다. 이미 토큰을 발급받은 세션의 토큰을 회수하는 작업은 다음 절처럼 따로 다룬다.

새 secret-id를 발급해도 이전 값이 자동으로 모두 없어지지는 않는다. 교체할 때는 어떤 accessor를 폐기할지 구별해야 한다. 특히 이 장의 1회용 값은 ‘잘 동작하는지 시험 로그인’ 한 번에도 소모된다. 시험에 쓴 secret-id를 실제 서비스가 다시 사용할 새 자격으로 전달하지 않는다.

## 8. 다 쓴 토큰 회수하기

5절 마지막 성공 로그인에서 받은 APP_TOKEN은 그 발급 시각부터 최대 15분간 유효하다. 이번 절은 **아직 유효한 토큰**을 서비스가 스스로 회수하는 실험이다. 래핑·폐기 절을 읽는 동안 이미 만료됐다면, 다음 두 줄로 새 secret-id와 앱 토큰을 받은 뒤 이어 간다. 만료되지 않았다면 다시 발급할 필요는 없다.

```sh
SECRET_ID=$(bao write -f -field=secret_id auth/approle/role/app/secret-id)
APP_TOKEN=$(bao write -field=token auth/approle/login role_id=$ROLE_ID secret_id=$SECRET_ID)
```

앱 토큰으로 자기 회수를 요청한 다음 같은 토큰으로 비밀을 읽어 본다.

웹으로 회수하려면 앱 토큰으로 로그인한 비공개 창에서 `write -f auth/token/revoke-self`를 실행한다. 아래 셸의 폐기 요청은 건너뛰고 같은 앱 토큰의 KV 조회가 거부되는지 확인한다.

![앱 토큰으로 자기 회수 요청에 성공한 화면](../assets/screenshots/04-app-revoke.png)

```sh
BAO_TOKEN="${APP_TOKEN:?앱 토큰 필요}" bao token revoke -self
BAO_TOKEN="${APP_TOKEN:?앱 토큰 필요}" bao kv get secret/app/db
```

`-self`는 요청에 사용한 자기 토큰을 폐기한다. 뒤의 조회는 `permission denied`로 실패한다. secret-id를 새로 발급하는 작업, secret-id를 폐기하는 작업, 앱 토큰을 폐기하는 작업의 대상이 모두 다르다는 점을 확인한다.

AppRole 토큰에도 이 기본 설정에서는 default 정책이 붙어 자기 회수가 허용된다. 역할에 `token_no_default_policy=true`를 설정하면 default가 빠진다. 그런 구성을 쓴다면 서비스 정책에 `auth/token/revoke-self` 경로의 `update` 권한을 직접 넣어야 한다. 지금 실습에서 역할 설정을 바꿀 필요는 없다.

## 9. 정리

컨테이너 셸을 종료하고 호스트 PowerShell에서 정리한다.

```sh
exit
```

웹 UI를 켰다면 실습 값을 입력한 웹 콘솔에 `clearall`을 입력해 출력과 명령 기록을 비우고 실습 탭을 닫는다. 04장 폴더의 같은 PowerShell에서 먼저 프록시를 제거하고 포트 변수를 지운다. CLI만 썼다면 바로 다음 `down`으로 간다.

```powershell
docker compose -f compose.yaml -f ../compose.web-dev.yaml rm -s -f web-ui
Remove-Item Env:OPENBAO_STUDY_UI_PORT
```

```powershell
docker compose down -v
cd ..
```

이 장의 dev 서버가 종료되면 남은 secret-id와 앱 토큰을 포함한 서버 상태도 사라진다. 별도로 적어 둔 자격증명 메모도 정리한다.

[00장의 정리 방법](../00-setup/README.md#5-정리-방법)으로 이 장의 자원을 확인한다. 05장은 여기서 만든 토큰을 이어 쓰지 않고 새 서버에서 Agent용 인증 자료를 준비한다.

### 화면과 실행 예시의 근거

화면 조작은 OpenBao **v2.7.2** 소스에서 확인했다. 인증 방식 목록에서 마운트를 추가하고, 역할·로그인은 웹 콘솔 명령으로 요청한다. [인증 방식 목록](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/vault/cluster/access/methods.hbs) · [마운트 폼](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/components/mount-backend-form.hbs) · [로그인 폼의 지원 방식](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/helpers/supported-auth-backends.js) · [웹 콘솔의 명령·응답 처리](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/lib/console-helpers.ts)

2026-12-02 격리한 04장 서버에서 웹으로 인증 방식을 켜고 역할을 만들었다. 웹 콘솔에서 로그인해 받은 앱 토큰으로 셸에서 비밀을 읽었고, 같은 secret-id로 재로그인했을 때 거부되는 것을 확인했다. **Tools → Lookup** 뒤에 같은 래핑 토큰으로 **Unwrap**이 성공했고, 셸에서 다시 풀면 거부됐다. [Lookup 화면](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/components/tool-lookup.hbs) · [Unwrap 화면](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/components/tool-unwrap.hbs) · [검증 기록](../docs/verification.md)

## 10. 확인 질문

직접 답을 생각한 뒤 해설을 펼쳐 확인한다.

1. role-id와 secret-id 중 무엇을 더 짧게 관리해야 하는가? 이유는?

<details>
<summary>해설</summary>

secret-id는 로그인 비밀이므로 수명과 사용 횟수를 짧게 제한한다. role-id는 역할 식별자이고 그 값 하나만으로 이 구성에 로그인할 수는 없다. 그렇다고 불필요하게 공개할 이유는 없다. 이 장은 secret-id를 발급 후 10분, 로그인 1회로 제한했고 성공 후 받은 앱 토큰은 별도의 최대 15분 수명을 가졌다.

</details>

2. 래핑 토큰을 받았는데 `unwrap`이 실패했다면 무엇을 의심하고 무엇을 해야 하는가?

<details>
<summary>해설</summary>

만료, 이미 소비한 토큰의 재사용, 잘못 복사한 값, 다른 서버에 대한 요청, 예상하지 못한 선소비 등을 확인한다. 오류만으로 가로채기라고 단정하지 않는다. 수신자가 응답을 받지 못했고 소비 경위도 확인되지 않으면 발급 담당자와 해당 secret-id를 식별해 폐기하고 새로 전달한다. 래핑 토큰은 서버에서 원 응답을 한 번 꺼내는 수단이며 secret-id나 비밀 조회용 앱 토큰과 다르다.

</details>

3. secret-id를 새로 발급하면 이전 secret-id는 어떻게 되는가?

<details>
<summary>해설</summary>

새 발급만으로 이전 값이 모두 폐기되지는 않는다. 이전 값은 자기 TTL 만료, 사용 횟수 소진, accessor를 통한 폐기 같은 조건에 따라 무효가 된다. 1회용 secret-id는 시험 로그인에서도 소모되므로 실제 서비스에 다시 쓰게 할 수 없다. 이미 로그인해 받은 앱 토큰의 수명과 회수도 별도로 관리한다.

</details>

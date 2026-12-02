# 05. Agent로 비밀값을 파일로 전달하기

앱이 OpenBao API를 직접 부르게 만들려면 앱마다 로그인, 토큰 갱신, 오류 처리를 넣어야 한다. OpenBao Agent는 이 일을 앱 옆에서 대신 맡는다. Agent가 AppRole로 로그인해 값을 조회하고, 템플릿으로 파일을 만들면 앱은 그 파일만 읽는다. 이 장에서는 Agent가 메모리(tmpfs)에 비밀 파일을 만들고 앱이 읽는 흐름을 구성한 뒤, 값 교체, Agent 재시작, 한 번만 실행하는 방식을 차례로 시험한다.

04장에서 직접 했던 AppRole 로그인을 이번에는 Agent에게 맡긴다. 이 장을 마치면 **서버의 값 변경, 파일 생성, 앱의 파일 재읽기, 토큰 회수**를 각각 구별해 확인할 수 있다. 실습은 04장의 서버를 이어 쓰지 않고, 이 장의 Compose 프로젝트에 새 dev 서버를 만든다. 04장의 컨테이너·로그인 정보·셸 변수는 가져오지 않는다.

명령은 저장소 루트에서 시작한다. `powershell` 블록은 호스트에서, `sh` 블록은 안내에 따라 들어간 ops 컨테이너 셸에서 실행한다. 여기서 앱은 DB에 연결하는 실제 서비스가 아니다. 파일의 버전과 해시를 시작 로그에 남긴 뒤 대기하는 모의 앱으로, 파일이 언제 다시 읽히는지 관찰하는 데 쓴다.

## 1. 구성

핵심 흐름은 OpenBao 서버가 값을 보관하고, Agent가 값을 받아 `db.json`을 만들고, 앱이 그 파일을 읽는 것이다. 아래 그림의 ops는 인증 자료를 준비하는 운영자 작업 공간이다. 앱으로 전달되는 것은 비밀 설정 파일이며, Agent가 로그인할 때 받은 토큰은 앱에 전달하지 않는다.

![운영자가 Agent 인증 자료를 공급하고 Agent가 OpenBao에서 조회한 값을 파일로 만들어 앱에 전달하는 흐름](../assets/diagrams/agent-flow.png)

[원본 도식 HTML](../assets/diagrams/agent-flow.html)

| 서비스 | 역할 | 실행 사용자 |
| --- | --- | --- |
| `bao` | dev 서버 | openbao(100:1000) |
| `ops` | 운영자 셸. 정책과 AppRole을 만들고 인증 자료를 `agent-auth`에 쓴다 | openbao(100:1000) |
| `agent` | 계속 실행하는 Agent. 로그인, 토큰 갱신, 템플릿 렌더링을 맡는다 | openbao(100:1000) |
| `app` | 시작할 때 `/secrets/db.json`을 한 번 읽는 앱 | 1002:1000 |
| `agent-once` | 한 번 렌더링하고 끝나는 Agent(9절) | openbao(100:1000) |
| `holder` | tmpfs 볼륨을 붙들어 두기만 하는 컨테이너 | 65534:65534 |

각 서비스는 별도 컨테이너다. 실행 사용자 표의 `100:1000`은 사용자 번호 UID 100, 그룹 번호 GID 1000을 뜻한다. Windows 로그인 계정 이름과는 다르다. 공유 파일의 접근 권한은 Linux의 숫자 UID·GID로 판단하므로, Agent와 앱의 UID가 달라도 GID 1000이 같으면 그룹에 허용된 읽기를 사용할 수 있다.

[compose.yaml](compose.yaml)의 `agent-auth`와 `secrets`는 local 볼륨 드라이버의 `driver_opts`로 만든 **공유 이름 있는 tmpfs 볼륨**이다. `type`과 `device`를 `tmpfs`로 정하고, `o`에는 크기 상한 `size=1m`, 소유자 `uid`, 그룹 `gid`, 디렉터리 권한 `mode`를 지정했다. 디스크에 영구 보관할 볼륨과 달리 마운트 사용이 끝나면 내용이 사라지는 구성이다.

실습 기록에서는 두 볼륨을 쓰는 컨테이너가 모두 멈추면 내용이 비워졌다. 앱만 재시작하는 동안에도 파일을 유지하려고 `holder`를 계속 실행한다. holder는 파일 내용을 읽는 작업 없이 볼륨 마운트만 유지한다. 실제 서버의 `/run`이 서버 실행 중 유지되는 상황을 Docker 실습에서 흉내 내는 보조 컨테이너다.

Agent의 `/agent/token`은 이 두 볼륨과 다르다. 서비스의 `tmpfs:`로 만든 **Agent 컨테이너 전용 마운트**이므로 앱이나 holder와 공유하지 않고, 해당 컨테이너가 멈추면 토큰 파일도 사라진다. tmpfs는 메모리 기반 저장 방식이지만 swap이나 메모리 덤프까지 포함해 비밀이 디스크에 남지 않는다고 보장하는 설정은 아니다.

## 2. 알아 둘 개념

Agent의 설정 [agent/agent.hcl](agent/agent.hcl)을 서버 주소, 로그인, 파일 생성 순서로 읽어 본다.

| 블록 | 하는 일 |
| --- | --- |
| `vault` | Agent가 접속할 OpenBao 주소를 지정한다. OpenBao에서도 블록 이름은 `vault`다 |
| `auto_auth`의 `method "approle"` | 파일에서 role-id와 래핑된 secret-id를 읽어 로그인한다. 다 읽은 secret-id 파일은 지운다 |
| `auto_auth`의 `sink "file"` | 받은 토큰을 파일에 기록한다 |
| `template_config` | 템플릿 전체의 재조회 주기와 실패 시 동작을 정한다 |
| `template` | 토큰으로 값을 조회해 템플릿을 파일로 렌더링한다 |

`mount_path = "auth/approle"`은 서버에서 AppRole 인증을 켠 경로다. `role_id_file_path`와 `secret_id_file_path`는 Agent가 로그인 입력을 읽을 파일을 가리킨다. 여기서 파일 경로를 지정하는 것과 서버의 인증 API 경로를 지정하는 것은 구별한다.

파일은 이름과 용도가 비슷해 혼동하기 쉽다. 다음 네 자료가 어디에 생기는지 먼저 구분한다.

| 자료 | 만드는 주체 | 읽는 주체와 경로 |
| --- | --- | --- |
| role-id | ops에서 실행한 CLI | Agent의 `/agent/auth/role-id` |
| 래핑 토큰 | ops에서 실행한 CLI | Agent의 `/agent/auth/secret-id`. 읽은 뒤 파일을 지운다 |
| 로그인으로 받은 토큰 | Agent의 sink | 일회성 실행에서는 래퍼가 `/agent/token/token`을 읽어 자기 토큰 회수를 요청한다 |
| 앱 설정 파일 | Agent의 template | 앱이 `/secrets/db.json`을 읽는다 |

ops에서 `bao login`으로 저장하는 운영자 로그인 파일은 이 표의 Agent 토큰 sink와 별개다. 앱에는 `/secrets`만 읽기 전용으로 연결하며 `/agent/token`은 연결하지 않는다.

비밀값을 앱 환경변수 대신 파일로 넘기면 앱의 `docker inspect` 환경변수 목록이나 프로세스 환경에 그 값을 넣지 않아도 된다. 파일 권한으로 읽을 주체를 제한할 수도 있다. 다만 파일에 읽기 권한이 있는 사용자나 호스트 관리자가 접근하지 못한다는 보장은 아니다. 앱은 파일을 언제 다시 읽을지도 정해야 한다. 이 장의 모의 앱은 시작할 때만 버전과 해시를 읽으므로 파일이 바뀌어도 새 로그를 보려면 재시작해야 한다.

[agent/db.json.ctmpl](agent/db.json.ctmpl)은 다음 템플릿으로 파일을 만든다. 렌더링은 이 틀의 빈자리를 조회한 값으로 채우는 작업이다. 별도 Consul 서버를 띄우는 절차는 없다.

```text
{{- with secret "secret/data/app/db" -}}
{"username": {{ .Data.data.username | toJSON }}, "password": {{ .Data.data.password | toJSON }}, "version": {{ .Data.metadata.version }}}
{{ end -}}
```

첫 줄의 `secret` 함수는 KV v2 API 경로를 조회하고, `with`는 받은 응답을 마지막 `end`까지 사용할 데이터로 삼는다. `.Data.data`에서 저장 필드를, `.Data.metadata.version`에서 버전 번호를 꺼낸다. CLI의 `secret/app/db`와 달리 실제 KV v2 API 경로에는 `data/`가 들어간다.

`| toJSON`은 값을 JSON 표기로 변환한다. 비밀번호에 따옴표나 줄바꿈이 있어도 JSON 문자열 규칙에 맞게 기록하려는 것이다. `{{-`와 `-}}`의 대시는 템플릿 주변의 불필요한 공백을 정리한다. `template`의 `source`는 이 원본 파일, `destination`은 생성할 `/secrets/db.json`, `perms = "0640"`은 결과 파일 권한이다. `error_on_missing_key = true`는 참조한 응답 필드가 없을 때 오류로 처리하게 한다.

`template_config`의 `exit_on_retry_failure = true`는 템플릿 조회가 재시도 끝에 실패하면 Agent를 종료하게 한다. 인증 입력을 얻는 `auto_auth`의 재시도와는 다른 설정이다. 인증이 안 되는 경우와 로그인 뒤 파일을 만들지 못하는 경우를 나눠 로그를 읽어야 하는 이유다.

## 3. 서버와 운영자 셸 준비

```powershell
cd 05-agent
docker compose up -d
```

`up -d`는 서비스를 백그라운드로 시작한다. 지금은 프로필이 없는 `bao`, `ops`, `holder`만 뜬다. 프로필은 선택적으로 띄울 서비스 묶음이며 Agent와 앱은 나중에 `agent` 프로필로 시작한다. ops는 OpenBao 서버가 아니라 CLI를 실행할 대기용 컨테이너다. `entrypoint: ["sleep", "infinity"]`로 기본 서버 명령을 대체했고, `init: true`로 종료 신호와 자식 프로세스 처리를 돕는다.

**웹 UI도 사용할 때만** 같은 PowerShell의 `05-agent` 폴더에서 아래 두 줄을 실행한다. `web-ui`는 브라우저 요청을 이 장의 `bao:8200`으로 전달한다. UI와 ops CLI에서 같은 비밀을 저장하면 같은 경로에 버전이 두 개 생긴다. [UI용 Compose 파일](../compose.web-dev.yaml)

```powershell
$env:OPENBAO_STUDY_UI_PORT = '18205'
docker compose -f compose.yaml -f ../compose.web-dev.yaml up -d --no-deps web-ui
```

[05장 웹 UI](http://127.0.0.1:18205/ui/)에서 **Method → Token**을 고르고 **Token** 칸에 `root`를 넣어 **Sign In**을 누른다. 이 로그인은 브라우저에만 적용된다. UI 사용 여부와 관계없이 아래 명령으로 ops 셸을 연다.

```powershell
docker compose exec ops sh
```

ops의 `BAO_ADDR=http://bao:8200`에서 `bao`는 같은 Compose 네트워크의 서버 서비스 이름이다. 다음 `sh` 블록은 이 셸에서 실행한다. 먼저 이 장의 dev 서버에 로그인한다.

```sh
bao login root
```

이 `root`는 이 장의 Compose에 지정한 dev 서버용 실습 토큰이다. `connection refused`가 나오면 `exit`로 나와 호스트에서 `docker compose ps -a`, `docker compose logs bao`를 확인한다. 서버 시작 로그가 나온 뒤 다시 ops 셸에 들어가 로그인한다. 서버가 종료됐다면 로그의 원인을 해결한 뒤 진행하며 로그인 명령을 무한 반복하지 않는다.

먼저 Agent가 쓸 읽기 정책을 등록한다. 웹에서는 **Policies → ACL Policies → Create ACL policy**에서 이름을 `app-read`로 정하고 이 장의 정책 파일 내용을 붙여 넣는다. 저장했으면 아래 ops 셸의 등록 명령을 건너뛴다. [policies/app-read.hcl](policies/app-read.hcl)

![app-read 이름과 읽기 규칙을 입력하는 정책 양식](../assets/screenshots/03-create-policy.png)

```sh
bao policy write app-read /policies/app-read.hcl
```

다음 표는 같은 서버에서 같은 작업을 하는 두 가지 방법이다. **저장과 활성화는 행마다 한쪽에서만** 실행한다. dev 서버에는 이미 KV v2 엔진 `secret/`이 있다.

| 작업 | 웹 UI (root) | ops 컨테이너 sh (root) |
| --- | --- | --- |
| 앱 설정 최초 저장 | **Secrets engines → secret/ → Create secret**. **Path for this secret**에 `app/db`를 넣는다. 첫 행에 `username`과 `app`, **Add**로 추가한 행에 `password`와 `not-a-real-secret-v1`을 넣고 **Save**를 한 번 누른다 | `bao kv put secret/app/db username=app password=not-a-real-secret-v1` |
| 저장 결과 조회 | **Secrets engines → secret/ → app/ → db → Secret**에서 **Version 1**을 확인한다 | `bao kv get secret/app/db`에서 `version`과 두 필드를 확인한다 |
| AppRole 인증 켜기 | **Access → Authentication methods → Enable new method → AppRole → Next**. **Path**는 `approle`로 두고 **Enable Method**를 누른다 | `bao auth enable approle` |
| 마운트 확인 | **Access → Authentication methods** 목록에서 `approle/`을 찾는다 | `bao auth list`에서 `approle/`을 찾는다 |

<details>
<summary>최초 저장과 AppRole 활성화 화면 보기</summary>

1절 구성도에서 서버가 맡은 부분부터 확인한다. 첫 저장 뒤 `app/db`에 **Version 1**이 보이고, 인증 목록에 `approle/`가 있으면 역할을 만들 차례다.

![같은 KV 폼에서 app/db의 두 필드를 채우는 예](../assets/screenshots/01-create-kv.png)

![서버에 처음 저장한 app/db의 Version 1](../assets/screenshots/05-kv-v1.png)

![AppRole을 기본 경로에 켜는 양식](../assets/screenshots/04-enable-approle.png)

![인증 방식 목록에 등록된 approle 경로](../assets/screenshots/04-auth-methods.png)

</details>

이제 방금 마운트한 경로 아래에 역할 `app`을 만든다. 브라우저라면 왼쪽 위 **Console**(터미널 아이콘)을 눌러 아래 한 줄을 입력한다. **Method Options**는 마운트 전체의 설정이므로 여기에 역할의 TTL을 입력할 필요가 없다.

```openbao-console
write auth/approle/role/app token_policies=app-read token_ttl=15m token_max_ttl=15m secret_id_ttl=10m secret_id_num_uses=1
```

**CLI로 역할을 만들 때만** 같은 ops 셸에서 다음 명령을 실행한다. 웹 콘솔로 이미 만들었다면 쓰기는 건너뛴다.

```sh
bao write auth/approle/role/app \
    token_policies=app-read \
    token_ttl=15m \
    token_max_ttl=15m \
    secret_id_ttl=10m \
    secret_id_num_uses=1
```

`token_policies=app-read`는 로그인 후 받을 토큰의 정책이다. `token_ttl`과 `token_max_ttl`은 토큰의 초기 수명과 갱신 한도를 각각 15분으로 둔다. `secret_id_ttl=10m`은 로그인 입력인 secret-id의 수명, `secret_id_num_uses=1`은 로그인에 한 번만 쓸 수 있다는 뜻이다. 줄 끝 `\`는 한 명령을 다음 줄까지 이어 쓰는 셸 표기다.

웹 콘솔의 `read auth/approle/role/app` 또는 ops의 `bao read auth/approle/role/app`으로 역할을 확인한다. 웹 콘솔의 API 응답은 TTL을 초로 표시하므로 토큰은 900, secret-id는 600이다. 여기까지는 역할 설정이다. 실제 로그인과 그 결과인 토큰 발급은 5절에서 Agent가 맡는다.

역할 조회에서 `secret_id_ttl`과 `token_ttl`을 비교한다. 여기까지 끝났으면 ops 셸에서 Agent에 넘길 파일을 만들 차례다.

![동일한 역할 설정을 조회한 화면. 토큰과 secret-id 각각의 TTL이 보인다.](../assets/screenshots/04-role-read.png)

## 4. Agent에 인증 자료 넘기기

**두 경로 공통으로 ops 셸에서** 실행한다. 아직 Agent를 띄우지 않은 상태에서 role-id와 래핑 토큰을 `agent-auth` 볼륨에 쓴다. `-field`는 응답 중 지정 필드만 출력하고, `>`는 그 출력을 파일에 저장한다. 같은 파일이 있으면 덮어쓴다.

```sh
bao read -field=role_id auth/approle/role/app/role-id > /agent/auth/role-id
```

다음 명령의 `-f`는 보낼 필드가 없어도 발급용 쓰기 요청을 보내게 한다. `-wrap-ttl=2m`은 응답을 2분짜리 래핑 토큰으로 감싸고, `-field=wrapping_token`은 그 토큰 문자열만 고른다.

```sh
bao write -wrap-ttl=2m -field=wrapping_token -f auth/approle/role/app/secret-id > /agent/auth/secret-id
ls -l /agent/auth
```

`ls -l`에서 `role-id`, `secret-id` 두 파일이 있는지 확인한다. `secret-id` 파일에 든 것은 래핑 토큰이다. Agent는 설정의 `secret_id_response_wrapping_path`와 생성 경로를 대조하고, 응답을 풀어 얻은 secret-id로 로그인한다. **이 토큰의 첫 unwrap과 첫 로그인은 Agent 몫이다.** 04장의 **Tools → Unwrap**이나 웹 콘솔 시험 로그인을 여기서 따라 하면 Agent가 쓸 기회를 소모한다.

`remove_secret_id_file_after_reading = true`는 Agent가 읽은 secret-id 파일을 지우는 설정이다. 로컬 파일 삭제, 래핑 토큰 한 번 풀기, secret-id로 로그인 한 번 하기, 로그인 토큰 회수는 각각 다른 동작이다. 파일이 없어졌다는 사실만으로 서버 토큰까지 폐기됐다고 판단하지 않는다.

**래핑 토큰 발급 후 2분 안에 다음 절에서 Agent를 띄운다.** 시간이 지났으면 래핑 토큰을 쓰는 위 명령을 다시 실행한다. 래핑 토큰 2분, 안에 든 secret-id 10분, 로그인한 뒤 받을 토큰 최대 15분은 서로 다른 수명이다. 아직 로그인하지 않았더라도 래핑 토큰이 만료되면 전달된 응답을 꺼낼 수 없다.

## 5. Agent와 앱 띄우기

`exit`로 ops 셸을 나와 `agent` 프로필을 띄운다.

```powershell
docker compose --profile agent up -d
docker compose --profile agent ps
```

`--profile agent`는 agent와 app 서비스를 활성화한다. 이 이름은 AppRole 역할 `app`이나 OpenBao 정책 이름과 별개인 Compose의 선택 묶음이다. `ps`로 Agent의 healthcheck 상태와 앱의 실행 상태를 본 뒤 로그를 읽는다.

```powershell
docker compose --profile agent logs agent
```

앱은 `depends_on`의 `service_healthy` 조건 때문에 Agent의 healthcheck가 성공한 뒤에 시작한다. 여기서 검사하는 것은 `test -s /secrets/db.json`, 즉 파일이 있고 크기가 0보다 큰지뿐이다. `interval: 2s`는 검사 간격, `retries: 60`은 unhealthy로 판단할 연속 실패 횟수다. 처음 빈 볼륨에서 파일 생성을 기다리는 실습용 조건이며, 이후 인증 성공이나 파일 최신성을 보장하지 않는다. 8절에서 그 한계를 확인한다.

Agent 로그에서는 다음 세 단계를 차례로 찾는다.

```text
agent.auth.handler: authentication successful, sending token to sinks
agent.sink.file: token written: path=/agent/token/token
agent: (runner) rendered "/agent/config/db.json.ctmpl" => "/secrets/db.json"
```

`authentication successful`은 로그인, `token written`은 sink 토큰 파일 기록, `rendered`는 앱 설정 파일 생성을 뜻한다. 파일이 없거나 앱이 시작되지 않았다면 이 중 어느 단계까지 진행됐는지 먼저 확인한다. 래핑 만료·인증 자료 누락이면 4절에서 새 자료를 공급한다.

이제 앱 로그를 본다.

```powershell
docker compose --profile agent logs app
```

앱 로그는 아래와 같다. `version=1`은 이 파일이 KV의 1번 버전을 담았다는 뜻이다. `sha256`은 파일 내용의 SHA-256 지문 앞 12글자로, 값 자체를 출력하지 않고 파일 변경을 비교하려고 쓴다. 암호화나 로그인 검증 결과는 아니며 파일 내용에 따라 달라진다.

```text
app: started as uid=1002 gid=1000
app: loaded version=1 sha256=563b5e50d817
```

모의 앱 명령도 [compose.yaml](compose.yaml)에서 읽어 볼 수 있다. YAML의 `|` 아래 여러 줄은 하나의 문자열로 보존돼 `sh -c`에 전달된다. 그 안의 `$$`는 Compose가 달러 기호를 먼저 치환하지 않고 컨테이너 셸에 넘기게 하는 표기다. 셸은 `id -u`와 `id -g`로 UID·GID를 출력하고, `grep -o`로 JSON의 version 부분을 골라 숫자를 꺼낸다. `sha256sum` 결과는 `cut -c1-12`로 앞 12글자만 표시한다. 마지막 `exec sleep infinity`는 셸을 대기 프로세스로 바꿔 컨테이너를 유지한다. 이 grep은 이 실습 파일 형식에 맞춘 추출이며 일반적인 JSON 검증기가 아니다.

Agent는 실행 중 토큰 갱신도 맡는다. 이 역할은 초기 수명과 최대 수명이 모두 15분이므로 갱신해도 발급 후 15분을 넘겨 쓸 수 없다. 다시 로그인하려면 새 secret-id가 필요하다. 7절까지는 로그인 후 15분 안에 진행하고, 시간이 지났으면 8절처럼 Agent를 재시작한 뒤 새 래핑 토큰을 공급한다.

## 6. 만들어진 파일과 권한 보기

호스트 PowerShell에서 파일 두 종류를 비교한다. `ls -la`는 숨김 항목을 포함한 권한·소유자·그룹을 보여 주고, `cat`은 파일 내용을 그대로 출력한다. 아래는 가짜 값만 넣은 실습 파일이다.

```powershell
docker compose exec ops ls -l /agent/auth
docker compose --profile agent exec agent sh -c "ls -la /secrets /agent/token; cat /secrets/db.json"
```

`sh -c`는 뒤의 문자열을 컨테이너 셸 명령으로 해석한다. 문자열 안 `;`는 두 명령을 순서대로 실행하는 구분자다. 앞 명령의 성공을 보장하는 기호는 아니므로 각각의 출력과 오류를 본다.

`/agent/auth`에는 `role-id`만 남아 있다. Agent가 secret-id 파일을 읽은 뒤 지웠기 때문이다. 비밀 파일과 토큰은 아래 권한으로 만들어진다.

```text
/agent/token:
-rw-------    1 openbao  openbao   26 ...  token

/secrets:
drwxr-x---    2 openbao  openbao   60 ...  .
-rw-r-----    1 openbao  openbao   70 ...  db.json
{"username": "app", "password": "not-a-real-secret-v1", "version": 1}
```

권한 문자열은 맨 앞 파일 종류 뒤에 소유자·그룹·그 밖의 사용자 순서로 세 글자씩 읽는다. `r`은 읽기, `w`는 쓰기, 디렉터리의 `x`는 안의 경로로 접근할 권한이다. `/secrets`의 `drwxr-x---`는 0750, `db.json`의 `-rw-r-----`는 0640이다. 따라서 앱 UID 1002가 소유자 UID 100과 달라도 GID 1000으로 파일을 읽는다. 토큰 파일의 0600은 소유자만 읽고 쓰게 하며, 전용 토큰 디렉터리의 0700도 소유자만 접근하게 한다.

Compose의 `:ro`는 앱의 볼륨 쓰기를 막는 설정이고, Linux의 UID·GID 권한은 파일 읽기 가능 여부를 정하는 별도 조건이다. 다음에는 다른 그룹으로 읽어 의도된 실패를 확인한다.

```powershell
docker compose --profile agent run --rm --no-deps --user 1003:2000 app cat /secrets/db.json
```

`run`은 기존 앱을 바꾸지 않고 app 서비스 설정으로 일회성 컨테이너를 만든다. `--no-deps`는 의존 Agent까지 시작하지 않게 하고, `--user 1003:2000`은 이번 명령의 실행 UID·GID를 바꾼다. 서비스 이름 뒤의 `cat`은 기본 앱 명령을 대체한다. `--rm`은 이 일회성 컨테이너를 끝난 뒤 지우며 공유 볼륨은 지우지 않는다.

```text
cat: can't open '/secrets/db.json': Permission denied
```

## 7. 값을 바꾸면 무엇이 언제 바뀌는가

Agent가 실행 중이고 앱 로그에 `loaded version=1`이 찍힌 상태에서 시작한다. 서버의 `app/db`에 v2를 **어느 한쪽에서만** 저장한다. 다른 쪽에서는 조회만 한다. 같은 값이라도 두 번 저장하면 버전이 3까지 올라간다.

| 작업 | 웹 UI (root) | 호스트 PowerShell |
| --- | --- | --- |
| 서버 값 교체 | **Secrets engines → secret/ → app/ → db → Secret**에서 최신 **Version 1**을 확인한다. **Create new version**을 눌러 `username`은 `app`으로 유지하고 `password`를 `not-a-real-secret-v2`로 바꾼 뒤 **Save**를 한 번 누른다 | `docker compose exec ops bao kv put secret/app/db username=app password=not-a-real-secret-v2` |
| 서버 결과 조회 | **Secret** 탭을 다시 열어 **Version 2**를 확인한다. `password` 행의 **show value**(눈 모양 버튼)로 v2 값을 읽는다. 버전 메뉴에서 **Version 1**을 선택하면 이전 값도 볼 수 있다 | `docker compose exec ops bao kv get secret/app/db`에서 `version`이 2이고 `password`가 새 값인지 확인한다 |

서버에서 **Version 2**를 확인한 시각을 기억해 둔다. 아래에서 Agent가 파일을 다시 쓴 시각, 앱이 그 파일을 읽은 시각과 비교한다.

![최신 버전을 열어 password를 v2로 고치는 양식](../assets/screenshots/01-edit-kv.png)

![저장 직후 서버에서 확인한 Version 2](../assets/screenshots/05-kv-v2.png)

여기까지 확인한 것은 **서버에 저장된 버전**이다. 브라우저를 새로 고쳐도 컨테이너 안의 파일을 읽거나 앱을 재시작하지 않는다. 다음 세 가지는 어느 쪽으로 저장했든 호스트 PowerShell에서 차례로 확인한다.

**① Agent가 파일을 다시 썼는가?** Agent는 `static_secret_render_interval = "10s"` 주기로 값을 다시 조회한다. 10초쯤 뒤 `rendered` 로그에서 이번 저장 이후의 시각과 목적지 `/secrets/db.json`을 찾는다. 이전의 최초 렌더링 줄도 검색에 포함된다. 10초는 재조회 설정이며 완료 기한은 아니다.

```powershell
docker compose --profile agent logs --timestamps agent | Select-String rendered
```

**② 파일과 앱이 읽은 버전은 각각 무엇인가?** 파일에서 `"version": 2`와 v2 비밀번호를 보고, 앱의 마지막 `loaded` 줄과 비교한다.

```powershell
docker compose --profile agent exec agent cat /secrets/db.json
docker compose --profile agent logs app
```

파일이 v2여도 앱의 마지막 로그는 아직 `loaded version=1`이다. 모의 앱은 시작할 때 파일을 한 번 읽고 대기한다. 파일이 여전히 v1이라면 먼저 Agent 로그에서 인증·조회 오류를 확인한다.

**③ 앱이 새 파일을 읽었는가?** 파일이 v2가 된 뒤 앱만 재시작한다.

```powershell
docker compose --profile agent restart app
docker compose --profile agent logs app
```

재시작 후 새로 추가된 `app: loaded version=2` 줄을 확인한다. 과거 로그의 version=1 줄이 수정되는 것은 아니다. 파일 갱신과 앱의 재읽기는 별개의 단계다. 실제 서비스에서는 파일 재읽기 기능이나 재시작 절차를 정하고 DB 연결 등 실제 사용까지 따로 확인해야 한다.

## 8. Agent가 재시작되면 secret-id가 다시 필요하다

```powershell
docker compose --profile agent restart agent
docker compose --profile agent logs --since 30s agent
docker compose --profile agent ps agent
```

```text
[ERROR] agent.auth.handler: error getting path or data from method: error="no known secret ID" backoff=1.73s
```

처음 받은 secret-id는 파일에서 읽은 뒤 지웠고 로그인 사용 횟수도 1회였다. 재시작한 Agent는 새 로그인 입력을 얻지 못해 재시도를 반복한다. `--since 30s`는 최근 30초 로그를 고르는 옵션이며 여러 시도의 로그가 함께 포함될 수 있다.

그런데 healthcheck가 다시 수행되면 `ps`가 `healthy`를 보여 줄 수 있다. 재시작 직후에는 `starting`으로 보일 수도 있다. 이전에 만든 파일이 holder가 유지하는 tmpfs에 남아 있어 파일 존재 검사는 성공하기 때문이다. **파일이 있다는 사실만으로 이번 인증이나 새 값 준비가 성공했다고 판단하면 안 된다.** 새 인증 로그와 렌더링 시각을 함께 확인한다.

새 래핑 secret-id를 넣으면 Agent가 다음 재시도에서 로그인할 수 있다. 설정의 `max_backoff = "5s"`는 인증 재시도 대기 간격의 상한이다. 발급·통신·파일 생성까지 5초 안에 모두 끝난다는 뜻은 아니다.

```powershell
docker compose exec ops sh -c "bao write -wrap-ttl=2m -field=wrapping_token -f auth/approle/role/app/secret-id > /agent/auth/secret-id"
docker compose --profile agent logs --since 30s agent
```

최근 로그에서 새 `authentication successful`을 찾는다. 이전 성공 줄만 보이면 새 시도의 시각인지 확인한다. 오류가 계속되면 4절의 파일 경로·래핑 수명과 서버 상태를 다시 확인한다.

## 9. 한 번만 실행하는 Agent와 토큰 회수

계속 실행하는 Agent 대신, 필요할 때 한 번 렌더링하고 끝내는 방식도 있다. `-exit-after-auth`로 실행한 Agent는 로그인과 sink 기록을 마치고, 템플릿 렌더링이 끝나기를 기다린 뒤 종료한다. 이때 Agent가 받은 토큰은 서버에 그대로 남는다는 점을 직접 확인한다.

`agent-once`는 같은 [agent.hcl](agent/agent.hcl)을 읽되 [agent/run-once.sh](agent/run-once.sh)를 먼저 실행하는 서비스다. 스크립트가 Agent를 감싸서 실행하고 뒤처리를 맡으므로 래퍼라고 부른다. 별도 `once` 프로필에 있어 계속 실행하는 Agent와 구분해 호출한다.

먼저 계속 실행하던 Agent를 멈추고, 서버에 있는 토큰 수를 센다.

```powershell
docker compose --profile agent stop agent
docker compose exec ops sh -c "bao list auth/token/accessors | tail -n +3 | wc -l"
```

`stop agent`는 계속 실행하는 Agent만 멈추고 컨테이너를 삭제하지 않는다. 토큰 개수 명령은 accessor 목록의 머리글 두 줄을 `tail -n +3`으로 건너뛴 뒤 `wc -l`로 남은 줄을 센다. 파이프 `|`는 왼쪽 출력을 오른쪽 명령의 입력으로 넘긴다. 이는 표 형식 출력에 맞춘 보조 관찰이며 특정 토큰의 유효성을 개별 조회하는 검사는 아니다.

이 숫자를 기억해 둔다. 이 절의 세 번의 토큰 수 확인은 이어서 바로 실행한다. 그 사이에 앞 절 Agent의 토큰이 만료되면 숫자가 줄어 비교하기 어려워진다. 먼저 v3를 한 번 저장한다. 7절처럼 UI의 최신 버전에서 **Create new version**으로 `username=app`, `password=not-a-real-secret-v3`를 저장했다면 바로 다음의 `kv put` 한 줄만 건너뛴다.

최신 버전이 **Version 3**이면 저장을 마친 것이다. 여기서부터는 PowerShell에서 일회성 Agent를 실행한다.

![일회성 Agent를 실행하기 전에 서버에 저장한 Version 3](../assets/screenshots/05-kv-v3.png)

```powershell
docker compose exec ops bao kv put secret/app/db username=app password=not-a-real-secret-v3
```

어느 쪽으로 저장했든 새 래핑 토큰을 파일로 공급한 뒤, 이번에는 회수 단계를 빼고 한 번 실행한다.

```powershell
docker compose exec ops sh -c "bao write -wrap-ttl=2m -field=wrapping_token -f auth/approle/role/app/secret-id > /agent/auth/secret-id"
docker compose --profile once run --rm agent-once --no-revoke
```

서비스 이름 뒤 `--no-revoke`는 Docker 옵션이 아니라 래퍼에 주는 실습용 인수다. 다음 출력은 회수를 생략한 실행의 기존 예다.

```text
run-once: agent exited with code 0
run-once: token left valid (--no-revoke)
```

이제 같은 개수 명령을 다시 실행한다.

```powershell
docker compose exec ops sh -c "bao list auth/token/accessors | tail -n +3 | wc -l"
```

다른 발급·만료가 없다면 개수가 하나 늘어난다. Agent 프로세스 종료와 서버의 토큰 폐기는 별개라, 회수하지 않은 토큰은 남은 유효기간 동안 유효하다. 이 역할은 최대 TTL을 15분으로 뒀다. `--no-revoke`에서도 래퍼는 로컬 sink 파일을 지우므로 파일이 없다고 서버 토큰까지 폐기됐다고 판단하지 않는다.

이번에는 새 인증 자료로 회수까지 하는 기본 실행을 해 본다.

```powershell
docker compose exec ops sh -c "bao write -wrap-ttl=2m -field=wrapping_token -f auth/approle/role/app/secret-id > /agent/auth/secret-id"
docker compose --profile once run --rm agent-once
docker compose exec ops sh -c "bao list auth/token/accessors | tail -n +3 | wc -l"
```

```text
run-once: agent exited with code 0
run-once: agent token revoked
```

래퍼는 Agent 실행 직후 `rc=$?`로 종료 코드를 보관하고, sink가 있으면 그 토큰을 `BAO_TOKEN`에 넣어 `bao token revoke -self`를 요청한다. `-self`는 요청에 사용한 자기 토큰을 폐기한다는 뜻이다. 회수 실패 시 최종 종료 코드를 1로 바꾸며, 로컬 sink 파일 삭제 후 `exit "$rc"`로 성공·실패를 호출자에게 전달한다. `set -u`는 미정의 변수 사용을 오류로 처리할 뿐 모든 실패를 자동 정리하는 설정은 아니다.

이번 실행에서 만든 토큰은 회수했으므로 직전 측정에서 개수가 늘지 않는 것이 비교 기준이다. 최초 개수를 N이라 하면 다른 만료·발급이 없을 때 회수 생략 후 N+1, 기본 실행 후에도 N+1이다. **앞에서 일부러 남겨 둔 토큰까지 회수한 것은 아니다.** 래핑 토큰 생성·소비나 다른 토큰 만료가 섞이면 전체 개수는 달라질 수 있다. 종료 코드, 렌더링된 파일 내용, `agent token revoked` 로그를 함께 본다.

인증 자료가 없거나 만료됐으면 일회성 Agent도 인증 재시도를 이어갈 수 있다. `-exit-after-auth`는 전체 실행 시간 제한이 아니다. 끝나지 않으면 `run`을 실행한 터미널에 이어지는 인증 오류를 먼저 확인한다. 새 인증 자료가 필요하면 같은 05장 폴더의 다른 PowerShell 창에서 8절의 발급 명령을 쓴다. Ctrl+C 등으로 중단하면 뒤의 회수 코드가 끝났다고 보장할 수 없고, sink 파일이 없거나 서버가 응답하지 않아도 회수가 보장되지 않는다. 회수 실패 로그를 성공으로 간주하지 않고 토큰의 남은 수명과 별도 회수 필요성을 확인한다.

일회성 실행이 성공하고 새 파일이 준비됐다면 앱을 재시작한다.

```powershell
docker compose --profile agent restart app
docker compose --profile agent logs app
```

마지막 줄에 `version=3`이 보인다. 앱을 재시작하는 동안에도 `holder`가 `secrets` 볼륨을 붙들고 있어서 파일이 남아 있다.

## 10. 특정 버전을 고정해서 받기(선택)

이 절은 9절을 끝내 계속 실행하는 Agent가 멈춰 있고, 파일에는 v3가 있는 상태에서 선택해서 진행한다. 템플릿의 경로 뒤에 `?version=N`을 붙이면 최신값 대신 지정 버전을 조회한다. 버전은 비밀 경로별로 매겨지므로 서로 다른 경로의 version=1이 같은 배포 시점이나 원자적 스냅샷을 뜻하지는 않는다. 편집기로 [agent/db.json.ctmpl](agent/db.json.ctmpl)의 첫 줄을 아래처럼 바꾼다.

```text
{{- with secret "secret/data/app/db?version=1" -}}
```

새 secret-id를 넣고 한 번 실행한 뒤 파일을 본다.

```powershell
docker compose exec ops sh -c "bao write -wrap-ttl=2m -field=wrapping_token -f auth/approle/role/app/secret-id > /agent/auth/secret-id"
docker compose --profile once run --rm agent-once
docker compose --profile once run --rm --no-deps --entrypoint cat agent-once /secrets/db.json
```

마지막 명령의 `--entrypoint cat`은 인증·렌더링 래퍼를 실행하지 않고 이미 만들어진 파일만 읽게 한다. `--no-deps`로 의존 서비스를 시작하지 않으며 이 컨테이너도 `--rm`으로 제거한다.

`"version": 1`과 `not-a-real-secret-v1`이 보인다. 확인했으면 템플릿 첫 줄을 `secret/data/app/db`로 되돌린다. 원본 템플릿을 되돌려도 이미 만든 db.json은 자동으로 최신값이 되지 않는다. 최신 파일을 다시 만들려면 새 인증 자료로 일회성 실행을 다시 해야 한다. 이 실습은 원본 복구 후 바로 정리해도 된다.

## 11. 정리

웹 UI를 켰다면 탭을 닫고 05장 폴더의 같은 PowerShell에서 먼저 프록시를 제거하고 포트 변수를 지운다. CLI만 썼다면 다음 `down`으로 간다.

```powershell
docker compose -f compose.yaml -f ../compose.web-dev.yaml rm -s -f web-ui
Remove-Item Env:OPENBAO_STUDY_UI_PORT
```

두 프로필을 모두 지정해 정리한다. `down`은 컨테이너와 프로젝트 네트워크를 제거하고, `-v`는 이름 있는 볼륨도 제거한다. 이 장의 dev 서버 저장소도 컨테이너와 함께 사라지므로 실습 토큰과 가짜 값은 다시 쓸 수 없다.

```powershell
docker compose --profile agent --profile once down -v
cd ..
```

이미지는 다음 장에서 재사용하므로 남긴다. 프로젝트 자원 잔여 확인은 [00장 정리 방법](../00-setup/README.md#5-정리-방법)을 따른다.

### 화면과 실행 예시의 근거

메뉴와 버튼은 OpenBao **v2.7.2**의 인증 방식·KV 화면 소스와 대조했다. [인증 방식 목록](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/vault/cluster/access/methods.hbs) · [마운트 폼](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/components/mount-backend-form.hbs) · [KV 버전 도구 모음](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/components/secret-edit-toolbar.hbs) · [KV 입력·저장 폼](https://github.com/openbao/openbao/blob/v2.7.2/ui/app/templates/components/secret-create-or-update.hbs)

10초 재조회, 파일 경로, 앱이 시작할 때 출력하는 버전과 해시는 이 장의 설정과 모의 앱 명령을 기준으로 설명했다. 로그 예시는 기존 실습 기록이며 이번 문서 수정에서 Docker나 브라우저로 재실행하지 않았다. [Agent 설정](agent/agent.hcl) · [앱 시작 명령](compose.yaml) · [기존 검증 범위](../docs/verification.md)

## 12. 확인 질문

직접 답을 생각한 뒤 해설을 펼쳐 확인한다.

1. Agent가 다시 렌더링한 파일을 앱이 바로 쓰지 않는 이유는 무엇인가?

<details>
<summary>해설</summary>

Agent의 파일 생성과 앱의 파일 재읽기는 다른 작업이다. 이 장의 모의 앱은 시작할 때 버전과 해시를 읽은 뒤 대기하므로 파일이 바뀌어도 새 loaded 로그를 남기지 않는다. 파일이 v2로 갱신됐는지 먼저 확인하고 앱을 재시작하면 새 버전을 읽는다. 실제 앱은 재읽기 기능·재시작·실제 연결 확인을 별도로 설계해야 한다.

</details>

2. healthcheck가 `healthy`인데도 새 값이 준비되지 않은 상황은 어떻게 생기는가?

<details>
<summary>해설</summary>

검사 명령은 `test -s /secrets/db.json`으로 파일의 존재와 크기만 본다. 이전 파일이 남으면 재시작한 Agent가 인증에 실패해도 검사가 다시 성공할 수 있다. 이번 실행의 인증·rendered 로그와 파일 버전을 함께 확인해야 한다. `depends_on`도 이 검사 조건에 따라 처음 앱 시작을 기다릴 뿐 지속적인 최신성까지 관리하지 않는다.

</details>

3. 일회성 Agent가 끝난 뒤 토큰을 회수하지 않으면 어떤 위험이 남는가?

<details>
<summary>해설</summary>

프로세스나 로컬 sink 파일이 없어져도 서버 토큰은 별도 폐기 전까지 남은 수명 동안 유효할 수 있다. 토큰을 얻은 주체는 그 정책 범위에서 요청할 수 있다. 이 장은 래퍼가 `revoke -self`를 요청하도록 했지만 회수 실패·강제 중단까지 성공을 보장하지는 않는다. `--no-revoke` 뒤의 기본 실행은 새로 받은 자기 토큰만 회수하며 앞에서 남긴 토큰까지 지우지 않는다.

</details>

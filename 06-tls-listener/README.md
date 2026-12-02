# 06. TLS 리스너

02장은 실습 편의를 위해 TLS를 끄고 HTTP로 API를 열었다. 네트워크로 API를 열 때는 TLS가 필요하다. 이 장에서는 실습용 CA와 서버 인증서를 만들어 TLS 리스너를 설정하고, 클라이언트가 서버 인증서를 어떻게 검증하는지 성공과 실패 사례로 확인한다.

목표는 HTTPS 주소로 접속하는 데서 그치지 않고, **CA를 모르는 오류와 접속 이름이 맞지 않는 오류를 구별하는 것**이다. 저장소 초기화·봉인 해제는 02장과 같지만 이 장의 서버·볼륨은 별도로 만든다. 앞 장의 서버나 해제 키를 이어 쓰지 않는다.

저장소 루트의 PowerShell에서 시작한다. `powershell` 명령은 호스트에서, `sh` 명령은 4절에서 들어갈 `client` 셸에서 실행한다. 호스트에 공개한 포트가 없으므로 인증서의 SAN에 `localhost`가 있어도 호스트 브라우저에서 이 서버의 UI를 열 수 없다.

### UI의 봉인 상태와 셸의 TLS 결과 비교하기

- **02장 UI** — [02장](../02-server-and-unseal/README.md) 서버를 [웹 실습 설정](../compose.web-server.yaml)으로 처음 띄웠다면, 초기화 직후 UI에서 봉인 해제 화면을 확인한다. 02장의 키로 해제하고 02장 6절까지 마치면, 그 서버의 UI에서 `secret/ → app/ → db`를 열어 `password` 필드를 찾는다.
- **06장 셸** — 4절의 `client`에서 CA를 지정하지 않은 `bao status`의 `unknown authority`, `BAO_CACERT=/tls/ca.pem`을 지정한 뒤의 `Sealed true`, 같은 CA로 컨테이너 IP에 접속했을 때의 SAN 오류를 차례로 비교한다. 봉인 상태가 보이는 두 번째 요청은 이미 TLS 검증을 통과했다. 5절의 KV 조회는 06장 서버에 저장한 값을 읽는다. 실습 CA는 이 셸에서만 지정하므로 호스트나 브라우저에 설치할 필요가 없다.

<details>
<summary>02장과 비교할 봉인 화면</summary>

02장의 **Unseal Progress**는 서버가 받은 조각 수다. 아래에서 06장 셸이 확인할 항목은 HTTPS 연결에 사용한 CA와 서버 이름이다.

![비교용 02장 Shamir 서버의 봉인 해제 진행률](../assets/screenshots/02-unseal-progress.png)

</details>

## 1. 알아 둘 개념

TLS는 통신을 암호화하고 접속 상대의 인증서를 검증하는 데 쓴다. CA는 인증서에 서명하는 발급자이며, 클라이언트는 신뢰할 CA의 인증서를 기준으로 서버 인증서를 검사한다. 서버 인증서는 서버 이름과 공개키 등을 담아 클라이언트에게 제시하는 자료다. 서버 개인키는 인증서와 짝인 비밀값으로 서버 쪽에서 보호해야 한다.

이 장에서는 인증서 검증 중 두 가지를 다룬다. 첫째, 서버 인증서가 신뢰하는 CA로 서명되었는가. 둘째, 접속한 이름이 인증서의 SAN(Subject Alternative Name)에 들어 있는가. SAN은 허용하는 DNS 이름과 IP 주소의 목록이다. 어느 한쪽이 맞지 않아도 접속을 거부한다. 실제 인증서 검증에는 유효기간 같은 다른 조건도 있다.

예를 들어 `https://bao:8200`으로 접속한다면 CA를 신뢰하는 것과 SAN에 DNS 이름 `bao`가 있는 것을 모두 만족해야 한다. 같은 서버의 IP로 접속하더라도 SAN에 그 IP가 없으면 이름 검증은 실패한다.

`bao` CLI와 Agent는 신뢰할 CA를 따로 지정할 수 있다. CLI는 `BAO_CACERT` 환경변수나 `-ca-cert` 옵션, Agent는 `vault` 블록의 `ca_cert`를 쓴다. `-tls-skip-verify`로 검증을 끌 수도 있지만 중간자 공격을 막지 못하므로 쓰지 않는다.

OpenBao Agent에서도 설정 블록 이름은 `vault`다. 별도 Vault 서버를 설치하라는 뜻이 아니다. 이번 장은 CLI로 검사하며 Agent의 TLS 접속은 설정 위치만 알아 둔다.

![클라이언트가 발급 CA를 신뢰하는지와 접속 이름이 SAN에 있는지를 각각 검사하며 두 실패를 구별하는 비교도](../assets/diagrams/ch06-tls-checks.png)

이 장의 두 실패는 CA를 신뢰하지 못하는 경우와 접속한 IP가 SAN에 없는 경우다. 두 조건을 모두 만족하면 TLS 연결이 성립하지만, 봉인 해제까지 끝났다는 뜻은 아니다. 인증서 설정과 실습 순서를 설명하는 개념도다. [그림을 크게 읽는 HTML](../assets/diagrams/ch06-tls-checks.html)

## 2. 인증서 만들기

[compose.yaml](compose.yaml)의 `certgen`은 인증서 생성 도구 서비스, `bao`는 서버, `client`는 CLI 접속용 컨테이너다. 먼저 서버가 시작할 때 읽을 인증서와 개인키를 만든다.

```powershell
cd 06-tls-listener
docker compose run --rm certgen
```

`run certgen`은 그 서비스 설정으로 새 일회성 컨테이너를 실행한다. `--rm`은 끝난 컨테이너를 지우지만 인증서를 기록한 이름 있는 `tls` 볼륨은 남긴다. `profiles: ["tools"]`로 평소 `up`에서는 제외한 서비스도 이름을 직접 지정한 `run`으로 실행할 수 있다.

[gen-tls.sh](gen-tls.sh)가 실습용 CA를 만들고 서버 인증서에 서명한 뒤 CA 개인키를 지운다. Alpine 컨테이너가 `apk add --no-cache openssl`로 OpenSSL을 설치하므로 인터넷이 필요하다. `--no-cache`는 패키지 인덱스 캐시를 계속 남기지 않게 한다. 스크립트가 패키지 설치나 인증서 생성 오류로 끝났다면 서버 기동으로 넘어가지 말고 그 오류부터 확인한다.

이 생성 단계는 빈 실습 볼륨에서 처음 한 번 진행한다. 같은 볼륨에서 다시 실행하면 기존 인증서·키를 새 것으로 만들므로, 이미 동작 중인 서버의 인증서를 갱신하는 절차로 사용하지 않는다. 마지막 출력의 예는 아래와 같다.

```text
-r--r--r--    1 100      1000           595 ... ca.pem
-r--------    1 100      1000           241 ... server.key
-r--r--r--    1 100      1000           627 ... server.pem
subject=CN=bao
issuer=CN=openbao-study-ca
X509v3 Subject Alternative Name:
    DNS:bao, DNS:localhost, IP Address:127.0.0.1
```

`ca.pem`은 클라이언트가 신뢰할 CA 인증서, `server.pem`은 서버가 제시할 인증서, `server.key`는 서버 개인키다. `subject=CN=bao`는 인증서 주체, `issuer=CN=openbao-study-ca`는 서명한 발급자를 보여 준다. SAN 줄에는 `bao`, `localhost`, `127.0.0.1`이 들어 있는지 확인한다. 마지막 IP와 달리 나중에 Docker가 정하는 컨테이너 IP는 이 목록에 없다.

파일 권한 줄의 `100 1000`은 사용자 UID와 그룹 GID다. 스크립트는 `chown 100:1000`으로 소유권을 맞추고, `chmod 0400 server.key`로 UID 100만 개인키를 읽게 했다. `chmod 0444`인 인증서 둘은 다른 사용자도 읽을 수 있다. 인증서는 공유할 자료지만 개인키는 보호할 자료라는 차이다.

클라이언트 검증에 필요한 자료는 `ca.pem`이다. 다만 **현재 Compose는 편의상 client에도 전체 `tls` 볼륨을 읽기 전용으로 연결한다.** client도 기본 UID 100을 사용하므로 이 구성을 서버 개인키가 클라이언트에서 분리된 사례로 보아서는 안 된다. `:ro`는 쓰기를 막으며 읽기를 막지는 않는다. 실제 배포에서는 클라이언트에 CA 인증서만 전달하는 경계를 따로 구성해야 한다.

<details>
<summary>인증서 생성 스크립트 읽어 보기</summary>

`openssl req -x509`는 이 실습의 자체 서명 CA 인증서를 만든다. `-newkey ec`는 새 타원곡선 키를 만들고 `-pkeyopt ec_paramgen_curve:P-256`은 곡선을 P-256으로 정한다. `-nodes`는 개인키 파일에 암호를 걸지 않아 서버 시작 때 암호 입력을 받지 않게 한다. 대신 파일 권한으로 보호한다. `-days 30`은 인증서 유효기간, `-subj`는 주체 이름, `-keyout`과 `-out`은 개인키와 결과 파일 경로다.

서버용 `req` 명령은 `server.csr`이라는 서명 요청을 만든다. `printf`는 SAN과 `extendedKeyUsage=serverAuth`를 `server.ext`에 쓴다. `serverAuth`는 TLS 서버 인증 용도다. 이어지는 `openssl x509 -req`는 그 요청을 받아 `-CA`와 `-CAkey`로 지정한 CA 인증서·개인키로 서명한다. `-in`은 입력 파일, `-extfile`은 확장 설정, `-CAcreateserial`은 발급 일련번호 파일을 만드는 옵션이다.

서명 뒤 `rm -f`로 CA 개인키와 CSR·확장 설정·일련번호 중간 파일을 지운다. 마지막 `openssl x509 -noout -subject -issuer -ext subjectAltName`은 인증서 본문 전체 대신 주체·발급자·SAN만 보여 준다. `>`는 파일로 출력하고, `>/dev/null`은 표준 출력을, `2>/dev/null`은 표준 오류를 버린다. 원인을 조사할 때 오류 출력이 숨겨지는 점에 주의한다. `set -e`는 실패 후 계속 진행하지 않게 하고 `set -u`는 미정의 변수 사용을 막는다.

</details>

## 3. TLS로 서버 띄우기

이제 인증서가 있는 `tls` 볼륨을 서버가 읽게 한다. [server.hcl](server.hcl)의 `tls_cert_file`은 `/tls/server.pem`, `tls_key_file`은 `/tls/server.key`다. 리스너 `address = "0.0.0.0:8200"`은 컨테이너의 모든 IPv4 인터페이스에서 API 요청을 받는 설정이며 호스트 포트 공개와는 별개다.

```powershell
docker compose up -d
docker compose logs bao | Select-String "Listener 1"
```

`logs bao`는 서버 로그를 읽고 PowerShell의 `Select-String`은 `Listener 1`이 있는 줄을 고른다. 그 줄 끝의 `tls: "enabled"`를 확인한다. 아직 로그가 없다면 잠시 뒤 다시 조회한다. 서버가 종료됐거나 키 읽기 오류가 있으면 `docker compose ps -a`, `docker compose logs bao`로 원인을 확인하고 해결한 뒤 진행한다.

주소 설정도 구별한다. client의 `BAO_ADDR=https://bao:8200`은 CLI가 찾아갈 대상이다. 서버의 최상위 `api_addr`는 서버가 알릴 API 주소이며, `cluster_addr=https://bao:8201`은 Raft의 노드 간 통신 주소다. `storage "raft"`의 `path`에는 저장 파일을 둘 위치를, `node_id`에는 노드 식별자를 지정했다.

## 4. 클라이언트에서 검증 실패와 성공 보기

호스트 PowerShell에서 실행 중인 client 컨테이너 안에 셸을 연다. 서비스 이름 `client`는 접속 도구가 들어 있는 컨테이너이며, CLI 프로그램 이름은 `bao`다.

```powershell
docker compose exec client sh
```

이후 `sh` 명령은 모두 이 client 셸에서 실행한다. 첫 요청은 CA를 지정하지 않고 보내는 의도된 실패다.

```sh
bao status
```

```text
Error checking seal status: Get "https://bao:8200/v1/sys/seal-status": tls: failed to verify certificate: x509: certificate signed by unknown authority
```

오류 끝의 `certificate signed by unknown authority`를 읽는다. 서버에 닿았지만 클라이언트가 실습용 CA를 신뢰하지 않아 인증서 검증을 거부했다. 이제 `export`로 현재 셸에서 실행할 CLI에 CA 파일 위치를 전달한다.

```sh
export BAO_CACERT=/tls/ca.pem
bao status
```

`Initialized false`, `Sealed true`가 보이면 TLS 연결은 성공한 것이다. 상태 API는 아직 초기화하지 않은 봉인 상태도 알려 준다. **암호화 연결 성공과 저장소 봉인 해제는 별개다.** 이때 `bao status`의 종료 코드는 봉인 상태를 뜻하는 2이며 TLS 접속 오류를 뜻하지 않는다.

CA를 신뢰한 상태를 유지하고 같은 서버를 이름 대신 컨테이너 IP로 부른다. `getent hosts bao`가 이름을 IP로 조회하고, 파이프 `|`로 받은 결과에서 `cut -d' ' -f1`이 공백으로 구분한 첫 필드를 고른다. `$(...)`는 그 명령 출력을 변수 `IP`에 저장하는 셸 표기다.

```sh
IP=$(getent hosts bao | cut -d' ' -f1)
bao status -address=https://$IP:8200
```

```text
x509: certificate is valid for 127.0.0.1, not 172.31.0.3
```

IP 값은 환경마다 다르다. CA는 맞지만 SAN에 그 컨테이너 IP가 없어서 거부된다. `-address`는 이 요청 한 번의 주소만 바꾸며 기존 `BAO_ADDR`은 바꾸지 않는다. 따라서 다음 절은 다시 `https://bao:8200`으로 접속한다. 클라이언트가 실제 접속에 쓸 이름·IP는 인증서 발급 때 SAN에 포함해야 한다.

## 5. TLS 위에서 초기화와 조회

client 셸에서 `BAO_CACERT`를 지정한 상태로 계속한다. 앞에서 상태 API에 접속만 했으며 저장소 초기화는 아직 하지 않았다. 이 장은 TLS에 집중하려고 `-key-shares=1`로 조각을 하나 만들고 `-key-threshold=1`로 그 하나만으로 해제한다. 여러 보관자의 승인을 생략하는 실습 값이며 운영 권고값은 아니다.

```sh
bao operator init -key-shares=1 -key-threshold=1
```

출력의 `Unseal Key 1`과 `Initial Root Token`을 이 장의 실습용 메모에 보관한다. 앞 장 키를 넣지 않는다. 다음 명령이 입력을 요청하면 `Unseal Key 1`을 붙여 넣는다.

```sh
bao operator unseal
```

`Sealed false`를 확인한다. Raft의 리더 선출 중이면 잠시 뒤 `bao status`로 `HA Mode active`도 확인한 다음 로그인한다. 로그인 입력에는 해제 키가 아닌 `Initial Root Token`을 넣는다.

```sh
bao login
```

서버 모드에는 `secret/` 엔진이 미리 없으므로 `-path=secret`으로 KV v2를 그 경로에 등록한다. 가짜 값을 쓰고 필드 하나만 읽는다.

```sh
bao secrets enable -path=secret kv-v2
bao kv put secret/app/db password=not-a-real-secret-v1
bao kv get -field=password secret/app/db
```

`-field=password`는 전체 표 대신 password 값만 출력한다. 마지막 결과가 `not-a-real-secret-v1`이면 신뢰한 HTTPS 연결로 초기화·해제·로그인·저장·조회를 마친 것이다. 403이면 로그인 토큰을, 봉인 오류면 해제 상태를, x509 오류면 CA·SAN·유효기간을 각각 확인한다. TLS 오류를 피하려고 검증을 끄지 않는다.

## 6. 운영에서 더 생각할 점

실습 스크립트는 CA 개인키를 서명 직후 지웠다. 운영에서는 조직의 CA나 별도 PKI가 인증서를 발급하고 CA 개인키를 보호한다. PKI는 발급·신뢰·갱신·폐기를 관리하는 공개키 기반 체계다. 실습 인증서도 유효기간이 30일이므로 오래된 볼륨을 그대로 쓰면 만료 때문에 접속이 실패할 수 있다. 재발급과 서버 반영·클라이언트 신뢰 변경은 별도 갱신 절차로 정해야 한다.

서버 개인키도 비밀값이다. 리스너는 이 서버가 봉인 해제되기 전에 키를 읽어야 하므로, 유일한 사본을 아직 열리지 않은 같은 OpenBao 저장소 안에만 두고 시작할 수는 없다. 서버 시작 전에 읽을 수 있는 공급 경로가 필요하다. TLS 키의 백업 사본을 저장하는 문제와 시작에 필요한 유일한 사본의 위치는 구별한다. 같은 호스트 안의 통신이라면 07장의 Unix 소켓으로 접속하는 방법도 살펴볼 수 있다.

## 7. 정리

`exit`로 컨테이너 셸을 나온 뒤 정리한다.

```powershell
docker compose down -v
cd ..
```

`down -v`는 컨테이너·프로젝트 네트워크와 이름 있는 볼륨을 제거한다. `tls`의 인증서·키와 `bao-data`의 저장소도 지워지므로 이 장의 해제 키와 토큰은 다시 쓸 곳이 없다. 이미지는 다음 장을 위해 남긴다.

## 8. 확인 질문

직접 답을 생각한 뒤 해설을 펼쳐 확인한다.

1. CA를 지정했는데도 접속이 실패했다면 무엇을 먼저 확인하는가?

<details>
<summary>해설</summary>

오류 문구로 실패 층부터 구별한다. 이 장의 두 번째 실패는 SAN에 접속한 IP가 없어서 생긴다. 같은 서버라도 접속 이름이 SAN과 맞는지 확인한다. 인증서 유효기간·CA 파일 경로·서버 실행 상태도 확인 대상이다. 봉인 상태를 출력한 종료 코드 2는 TLS 실패와 다르다.

</details>

2. `-tls-skip-verify`를 쓰면 안 되는 이유는?

<details>
<summary>해설</summary>

상대 서버 인증서 검증을 건너뛰면 올바른 서버와 연결했는지 확인하지 못해 중간자 공격을 막기 어렵다. 학습 중 오류가 나면 CA 신뢰·SAN·유효기간·접속 위치를 고쳐야 하며 검증을 끄는 것으로 해결하지 않는다.

</details>

3. 서버 TLS 개인키를 OpenBao에 저장해 두고 쓰기 어려운 이유는?

<details>
<summary>해설</summary>

같은 서버의 아직 봉인된 저장소 안에 유일한 사본이 있다면 리스너를 시작할 키를 꺼낼 수 없다. 저장소를 열기 전에 리스너가 읽을 수 있는 키 공급 경로가 필요하다. 모든 OpenBao에 개인키 사본을 저장할 수 없다는 뜻은 아니며 최초 시작의 의존성에 관한 제약이다.

</details>

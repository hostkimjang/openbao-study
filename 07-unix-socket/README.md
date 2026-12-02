# 07. Unix 소켓으로 API 노출 줄이기

서버 한 대에서 OpenBao와 Agent가 함께 실행된다면 두 프로세스 사이에 Unix 소켓으로 요청을 주고받을 수 있다. Unix 소켓은 파일 경로를 접속점으로 쓰는 통신 방식이다. 이 접속점에는 Linux 파일 권한을 적용하므로 소켓에 닿을 사용자를 나눌 수 있다. 06장의 TLS 리스너와 달리 Unix 소켓 접속 자체에 TLS 개인키는 필요 없다.

이 장의 목표는 **소켓에 접속할 권한과 비밀값을 읽을 권한의 차이**, 디렉터리·소켓 권한, 컨테이너별 localhost를 구별하는 것이다. 02장의 초기화·봉인 해제와 06장의 TCP 리스너 개념을 바탕으로 하되, 별도 서버와 볼륨을 만드는 독립 실습이다. 앞 장의 서버나 키는 사용하지 않는다. OpenBao 2.7.2에서 확인한 소켓 권한 설정 조건은 7절에서 직접 재현한다.

Raft 때문에 남겨 둘 TCP 리스너도 API를 제공한다는 점은 처음부터 알아 둔다. 이 실습은 다른 일반 컨테이너의 TCP 접속을 막고 소켓으로 접근하게 하지만, 호스트 관리자나 모든 실행 구성을 상대로 API 접근을 소켓 하나로만 제한했다는 뜻은 아니다. 구체적인 범위는 2절과 6절에서 확인한다.

## 1. 구성과 설정

저장소 루트의 PowerShell에서 시작한다. 이 실습의 사용자는 Windows 로그인 사용자가 아니라 Docker가 실행하는 Linux 컨테이너의 사용자다. Windows 경로에 소켓 파일을 만들지 않고 Docker 볼륨을 컨테이너끼리 공유한다.

| 서비스 | 실행 사용자 | 소켓 접속 |
| --- | --- | --- |
| `bao` | openbao(100:1000) | 소켓 소유자 |
| `member` | 1001:1000 | 소켓 그룹(1000)에 속해 접속할 수 있다. Agent 역할이다 |
| `outsider` | 1002:2000 | 그룹 밖이라 접속할 수 없다. 같은 호스트의 다른 앱 역할이다 |

실행 사용자 표의 `UID:GID`에서 앞은 사용자 번호, 뒤는 기본 그룹 번호다. `member`는 UID가 서버와 달라도 그룹 1000이 같고, `outsider`는 그룹도 다르다. 두 컨테이너는 실제 Agent나 앱을 실행하지 않고 `sleep infinity`로 대기하다가 `exec`로 전달한 명령을 수행하는 비교용 클라이언트다. Compose의 `user`로 실행 UID·GID를 정하고 `init: true`로 종료 신호·자식 프로세스 처리를 돕는다.

세 컨테이너는 이름 있는 `bao-socket` 볼륨을 각자의 `/run/openbao`에 연결한다. 서버가 만든 소켓을 다른 컨테이너도 같은 경로로 볼 수 있는 이유다. [compose.yaml](compose.yaml)의 `driver_opts`에서 `type`과 `device`는 `tmpfs`, `o`는 크기·소유권·권한을 전달하는 마운트 옵션이다. `size=1m`은 크기 상한, `uid=100`, `gid=1000`은 소유자·그룹, `mode=0750`은 디렉터리 권한이다.

0750은 소유자에게 `rwx`, 그룹에게 `r-x`, 나머지에게 권한 없음을 뜻한다. 디렉터리의 `r`은 목록 읽기, `w`는 항목 생성·삭제, `x`는 안의 경로로 접근할 권한이다. 소켓 파일에 닿기 전 이 상위 디렉터리를 통과해야 한다.

[server.hcl](server.hcl)에는 리스너가 두 개 있다.

| 리스너 | 설정 | 쓰임 |
| --- | --- | --- |
| `unix` | `/run/openbao/api.sock`, `0660`, 소유자 100, 그룹 1000 | 운영자와 Agent가 쓰는 API |
| `tcp` | `127.0.0.1:8200`, 클러스터 `127.0.0.1:8201` | Raft가 요구하는 클러스터 주소 |

Unix 리스너의 `address`는 소켓 파일 경로다. `socket_mode="0660"`은 소유자·그룹 읽기와 쓰기를 허용하며, `socket_user`와 `socket_group`은 소켓 파일의 소유 UID·GID다. Linux의 Unix 스트림 소켓 연결에는 쓰기 권한이 필요하다. 따라서 디렉터리 접근과 소켓 쓰기 두 조건을 함께 만족해야 한다.

TCP 리스너의 8200은 API 포트, 8201은 클러스터 통신 포트다. 서버가 한 대여도 Raft 저장소를 시작하는 조건은 남아 있으므로 TCP 설정을 둔 이유를 다음 절에서 살펴본다.

![호스트와 컨테이너마다 localhost가 다르며 member는 bao의 loopback TCP 대신 공유 Unix 소켓으로 접속하는 주소 경계](../assets/diagrams/ch07-addresses.png)

같은 `127.0.0.1`이라도 어느 프로세스에서 요청하느냐에 따라 가리키는 대상이 다르다. 이 장의 `compose.yaml`과 `server.hcl`을 바탕으로 그린 주소 관계도다. [그림을 크게 읽는 HTML](../assets/diagrams/ch07-addresses.html)

## 2. 2.7.2에서 확인한 두 가지 주의점

**소켓 권한은 세 값을 모두 적어야 적용된다.** `socket_mode`, `socket_user`, `socket_group` 중 하나라도 빠지면 이 버전의 OpenBao는 오류 없이 권한 설정 전체를 건너뛴다. 이 이미지의 실습 기록에서는 그때 소켓이 `srwxr-xr-x`로 만들어졌다. 구체적인 기본 모드는 실행 환경의 umask에도 영향을 받으므로 모든 환경의 고정값으로 외우지 않는다. 이 출력에서는 소유자만 쓰기 권한이 있어 일반 그룹 사용자가 연결할 수 없다. 7절에서 같은 조건을 확인한다.

root가 아닌 프로세스는 파일 소유권을 다른 사용자에게 넘길 수 없고, 자신이 속한 그룹으로만 그룹을 바꿀 수 있다. 이 실습의 서버는 openbao(100:1000)로 돌기 때문에 `socket_user`에 서버 사용자 자신인 100을, `socket_group`에 1000을 적었다.

**Raft 저장소는 TCP 클러스터 리스너가 필요하다.** Unix 리스너만 두면 서버는 뜨지만 로그에 `clustering not disabled but no addresses to listen on`이 남고, 해제 요청은 `* cluster addresses not found`(500)로 실패한다. `disable_clustering = true`를 넣으면 `disable clustering cannot be set to true when Raft is the storage type`으로 서버가 시작하지 않는다. 그래서 TCP 리스너를 127.0.0.1에만 묶어 둔다.

TCP 리스너의 `cluster_address`는 클러스터 통신을 받을 위치다. 최상위 `cluster_addr`는 그 통신에 사용할 주소로 서버가 알릴 값이며 이름이 비슷해도 설정 위치와 역할이 다르다. `api_addr`도 API 주소로 알릴 값으로, CLI가 접속할 `BAO_ADDR`나 실제 소켓 파일 경로를 정하는 키는 아니다. `tls_disable=true`는 이 TCP API 리스너의 TLS를 끈다. `cluster_addr`의 https 표기와는 구별한다.

이 TCP 리스너도 API를 제공한다. 현재 Compose처럼 네트워크 공간을 분리한 구성에서는 member가 쓰는 127.0.0.1과 bao가 쓰는 127.0.0.1이 다르다. member의 localhost로 bao 내부에 접속할 수는 없다. 반면 호스트에 직접 설치하면 같은 호스트의 로컬 프로세스가 loopback API에 닿을 수 있다. 소켓 권한은 토큰과 정책 검사를 대신하지 않으며 호스트 관리자 권한까지 차단하는 경계도 아니다.

소켓 권한 세 값의 조합 조건은 [listener_unix.go의 해당 조건](https://github.com/openbao/openbao/blob/9e0a0d3c3504a0a00b45e61355afac5e35c78379/internal/command/server/listener_unix.go#L21-L30)에서 확인할 수 있다. 설정 항목은 [Unix 리스너 문서](https://openbao.org/docs/configuration/listener/unix/)를 참고한다. 위의 Raft 오류 메시지는 2026-11-09에 이 이미지로 실행해 본 기존 결과다.

## 3. 서버 띄우고 소켓 보기

```powershell
cd 07-unix-socket
docker compose up -d
```

백그라운드 기동 뒤, 실행 중인 bao 컨테이너에서 소켓 디렉터리를 조회한다. `exec` 뒤 첫 `bao`는 서비스 이름이며 `ls -la`는 숨김 항목까지 긴 형식으로 표시하는 Linux 명령이다.

```powershell
docker compose exec bao ls -la /run/openbao
```

```text
drwxr-x---    2 openbao  openbao         60 ... .
srw-rw----    1 openbao  openbao          0 ... api.sock
```

`.`은 현재 디렉터리이고 맨 앞 `d`는 디렉터리라는 뜻이다. `api.sock` 맨 앞의 `s`는 소켓 파일을 뜻한다. 뒤의 `rw-` 두 묶음은 소유자와 그룹의 읽기·쓰기, 마지막 `---`는 다른 사용자 권한 없음이다. 이름이 openbao로 표시돼도 실제 권한 판단은 앞에서 지정한 UID 100·GID 1000으로 한다.

소켓이 아직 안 보이면 잠시 뒤 한 번 더 조회한다. 계속 없거나 서비스가 멈췄다면 `docker compose ps -a`, `docker compose logs bao`로 기동 오류를 확인한다. 소켓이 없는 오류를 권한 비교 결과로 해석하지 않는다.

## 4. 소켓으로 초기화와 해제

bao 컨테이너의 `BAO_ADDR`은 `unix:///run/openbao/api.sock`이다. `unix://` 뒤에 절대 경로 `/run/...`가 이어져 슬래시가 세 개다. 이번 CLI 요청은 이 파일을 통신 경로로 쓴다. 이 장은 접속 권한에 집중하려고 해제 키 1개 중 1개로 설정한다. 여러 보관자 승인을 생략하는 실습 값이다.

```powershell
docker compose exec bao sh
```

```sh
echo $BAO_ADDR
```

이 `echo` 출력이 위 소켓 주소인지 확인한다. 이어서 이 장의 빈 저장소를 초기화한다. `-key-shares`는 만들 조각 수, `-key-threshold`는 해제에 필요한 서로 다른 조각 수다.

```sh
bao operator init -key-shares=1 -key-threshold=1
```

출력의 `Unseal Key 1`을 실습용으로 보관한다. 다음 명령이 입력을 요청하면 그 키를 넣는다. `Initial Root Token`은 API 관리자 인증용이며 이 장의 해제 입력으로 쓰지 않는다.

```sh
bao operator unseal
```

입력을 요청하면 이 절에서 지정한 해제 키 조각 하나를 넣는다. 응답이 돌아온 뒤 다음 블록을 실행하며, 다음 해제 요청에는 서로 다른 조각을 사용한다.

```sh
bao status
```

`Sealed false`가 되면 해제된 것이다. root 토큰은 이 장에서 쓰지 않는다. 이후 비교 명령은 호스트에서 실행하므로 `exit`로 셸을 나온다.

## 5. 그룹 안과 밖에서 접속하기

![UID와 GID를 디렉터리 0750과 소켓 0660에 대조해 member와 outsider의 접속 가능 여부를 나누는 권한 경계](../assets/diagrams/ch07-permissions.png)

먼저 Linux 파일 권한이 소켓 연결을 허용해야 한다. 연결된 뒤에도 비밀 조회에는 별도의 토큰·정책 검사가 필요하다. 아래 사용자·권한 값은 이 장의 Compose·리스너 설정에서 가져온 개념도다. [그림을 크게 읽는 HTML](../assets/diagrams/ch07-permissions.html)

```powershell
docker compose exec member id
```

`id`는 명령 실행 사용자를 보여 준다. `uid=1001 gid=1000(openbao)`이면 서버와 사용자는 달라도 소켓 그룹에는 속한다. 그 사용자로 API 상태를 확인한다.

```powershell
docker compose exec member bao status
```

`Sealed false`라는 상태 응답이 오면 member가 소켓으로 서버에 닿은 것이다. **이 성공은 비밀값을 읽을 수 있다는 뜻이 아니다.** 상태 API에는 토큰이 필요 없지만 비밀값 조회는 서버에 닿은 뒤에도 토큰과 정책 검사를 통과해야 한다.

다음은 그룹 밖 사용자로 시도하는 의도된 실패다.

```powershell
docker compose exec outsider bao status
docker compose exec outsider ls /run/openbao
```

```text
Error checking seal status: Get "http://localhost/v1/sys/seal-status": dial unix /run/openbao/api.sock: connect: permission denied
ls: can't open '/run/openbao': Permission denied
```

오류에서 실제 전달 경로를 보여 주는 부분은 `dial unix /run/openbao/api.sock`, 실패 원인은 `permission denied`다. 앞에 `http://localhost`가 보여도 이 요청이 TCP localhost로 바뀐 것은 아니다.

outsider는 상위 디렉터리 접근과 소켓 쓰기 권한이 모두 없다. 이번 실험은 두 제한이 함께 적용된 결과이며, 어느 하나만 따로 시험한 것은 아니다. 거부는 Linux 파일 권한 단계에서 일어나 OpenBao의 토큰 검사까지 가지 않는다. 여기서 새 토큰을 발급받는 것으로 해결할 수는 없다.

### UI의 읽기 정책과 셸의 소켓 권한 비교하기

- **03장 UI** — [03장 정책 실습](../03-policies-and-tokens/README.md)에서 `app-read`를 등록하고 [웹 실습 설정](../compose.web-dev.yaml)으로 연 03장 UI에 그 장의 관리자 토큰으로 로그인한다. **Policies**에서 `app-read`를 열어 `secret/data/app/*`에 허용한 동작이 `read`인지 확인한다. 이 규칙은 서버가 받은 API 요청에 적용된다.
- **07장 셸** — 위의 `member`(1001:1000)와 `outsider`(1002:2000)가 같은 `bao status`를 보냈을 때 한쪽만 응답을 받은 이유를 디렉터리 `0750`, 소켓 `0660`에서 찾아본다. 이 장의 소켓은 컨테이너끼리 공유하고 TCP는 `bao` 내부의 loopback에만 묶여 있다. 호스트 브라우저에는 07장 서버로 가는 경로가 없다.

<details>
<summary>03장의 읽기 정책 화면</summary>

03장 관리자 화면에서 경로와 `read` 규칙을 찾는다. 07장의 소켓 접근 결과는 이 규칙을 검사하기 전에 운영체제가 소켓 연결을 허용하는지 보여 준다.

![비교용 03장 관리자 화면에서 읽는 app-read 정책](../assets/screenshots/03-policy-saved.png)

</details>

## 6. 네트워크로는 닿지 않는다

정확히는 **이 Compose 구성의 다른 일반 컨테이너에서 bao의 TCP API로는 닿지 않는다.** 네트워크 통신이 모두 사라진다는 뜻은 아니다. 다음 두 명령으로 호출 위치 차이를 비교한다. 앞 절에서 서버를 해제한 상태로 진행한다.

```powershell
docker compose exec member wget -qO- http://bao:8200/v1/sys/health
```

`wget`은 HTTP 요청 도구다. `-q`는 진행 출력을 줄이고 `-O-`는 응답을 파일 대신 화면으로 출력한다. `/v1/sys/health`는 OpenBao 상태 API 경로다. 이 요청은 member에서 bao의 컨테이너 네트워크 주소로 향하지만 서버가 그 인터페이스에 8200을 열지 않아 `Connection refused`로 실패한다. 이 절에서는 그 실패가 기대 결과다.

같은 요청을 bao 컨테이너 내부에서 자신의 loopback 주소로 보낸다.

```powershell
docker compose exec bao wget -qO- http://127.0.0.1:8200/v1/sys/health
```

두 번째 명령은 `"sealed":false`가 담긴 JSON을 돌려준다. 2절에서 말한 loopback API가 이것이다. 두 번째도 실패하면 바로 소켓 권한 문제로 보지 말고 서버 상태와 로그를 확인한다. 방금 해제한 직후라면 리더 선출이 끝났는지도 `bao status`로 확인한다.

## 7. socket_user를 빼면 무엇이 달라지는가

[server-missing-user.hcl](server-missing-user.hcl)은 `socket_user` 한 줄만 뺀 설정이다. [compose.missing-user.yaml](compose.missing-user.yaml)로 bao의 설정 파일만 바꿔 다시 띄운다.

`-f`는 사용할 Compose 파일을 지정한다. 두 번 지정하면 기본 파일에 뒤 파일을 합친다. 덮어쓰기 파일은 같은 컨테이너 대상 경로 `/openbao/config/server.hcl`에 연결할 호스트 파일을 바꾸며 Raft 데이터 볼륨은 유지한다. 원본 compose.yaml을 편집하는 명령은 아니다.

설정 연결이 바뀌어 bao 컨테이너가 재생성되면 Shamir 서버는 다시 봉인된다. 이 비교에서는 해제 여부보다 **상태 API까지 접속할 수 있는가**를 본다.

```powershell
docker compose -f compose.yaml -f compose.missing-user.yaml up -d bao
docker compose exec bao ls -l /run/openbao
```

```text
srwxr-xr-x    1 openbao  openbao          0 ... api.sock
```

`socket_mode`와 `socket_group`을 적었는데도 위 목록에서는 그룹에 쓰기 `w`가 없는 `srwxr-xr-x`로 보인다. 소켓이 생성된 것을 확인한 뒤 member에서 접속한다. 아직 생성되지 않았다면 서버 로그를 보고 잠시 뒤 조회한다. 기동 실패와 권한 거부를 섞어 판단하지 않는다.

```powershell
docker compose exec member bao status
```

```text
Error checking seal status: Get "http://localhost/v1/sys/seal-status": dial unix /run/openbao/api.sock: connect: permission denied
```

이 실습 조건에서는 `socket_mode`와 `socket_group`을 적었는데도 요청한 0660이 적용되지 않고 그룹 사용자도 접속하지 못했다. 서버는 이 누락을 설정 오류로 알리지 않는다. `srwxr-xr-x`의 그룹 부분에는 쓰기 `w`가 없다는 점을 읽는다.

이제 기본 Compose 파일만 사용해 원래 설정으로 되돌린다. `-f` 선택은 매 명령의 구성을 정하는 것이므로 직전 덮어쓰기가 기본 파일 자체에 저장된 것은 아니다.

```powershell
docker compose up -d bao
docker compose exec bao ls -l /run/openbao
docker compose exec member bao status
```

소켓이 다시 `srw-rw----`가 되고 member의 `bao status`가 응답하면 접근 권한 복원이 된 것이다. 서버가 다시 시작했으므로 `Sealed true`로 보이는 것이 정상이다. 봉인 상태의 status 종료 코드 2를 소켓 접속 실패와 혼동하지 않는다. 이 장에서는 다시 해제할 필요 없이 정리한다.

## 8. 정리

호스트 PowerShell의 07장 폴더에서 실행한다. `down -v`는 컨테이너·프로젝트 네트워크와 이름 있는 볼륨을 제거한다. 소켓뿐 아니라 Raft 데이터도 없어지므로 이 장의 해제 키·토큰은 이후 실습에서 사용하지 않는다.

```powershell
docker compose down -v
cd ..
```

## 9. 확인 질문

직접 답을 생각한 뒤 해설을 펼쳐 확인한다.

1. 소켓 파일의 권한이 `srwxr-xr-x`면 누가 API에 접속할 수 있는가?

<details>
<summary>해설</summary>

이 실습의 Linux에서는 연결에 쓰기 권한이 필요하므로 일반 사용자 중에는 소유자만 가능하다. 그룹·그 밖의 사용자는 `r-x`에 쓰기가 없어 거절된다. 상위 디렉터리 접근 권한도 필요하며 root 같은 관리자 권한은 별도로 고려해야 한다. 소켓에서 보이는 x를 일반 실행 파일의 실행 권한처럼 해석하지 않는다.

</details>

2. Unix 소켓만 쓰고 싶은데 TCP 리스너를 남겨야 하는 이유는? 남긴 리스너는 어떻게 제한했는가?

<details>
<summary>해설</summary>

이 버전의 Raft 저장소는 클러스터 수신 주소가 필요하고 `disable_clustering=true`도 허용하지 않았다. 그래서 TCP API 8200과 클러스터 8201을 bao 컨테이너의 127.0.0.1에 묶었다. 다른 일반 컨테이너에서는 닿지 않지만 bao 내부 loopback API는 남는다. 직접 호스트 설치나 네트워크 공간을 공유하는 구성까지 같은 경계라고 가정하지 않는다.

</details>

3. 소켓 접근 권한이 있는 사용자도 토큰 없이 비밀값을 읽을 수 있는가?

<details>
<summary>해설</summary>

소켓 권한은 요청을 서버까지 전달할 수 있는지를 정한다. 비밀값 조회에는 그다음 OpenBao의 토큰·정책 검사가 적용된다. member가 토큰 없이 성공한 것은 상태 조회이며 비밀값 조회가 아니다. outsider의 permission denied는 그 이전 Linux 권한 단계의 거절이다.

</details>

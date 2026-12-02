#!/bin/sh
# 실습용 CA와 서버 인증서를 만든다. 운영에서는 조직의 CA나 별도 PKI로 발급한다.
set -eu

apk add --no-cache openssl >/dev/null
cd /tls

# 1. 실습용 CA(P-256 EC 키, 30일)
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 30 \
  -subj "/CN=openbao-study-ca" -keyout ca.key -out ca.pem 2>/dev/null

# 2. 서버 키와 서명 요청. 클라이언트가 접속할 이름을 SAN에 모두 넣는다.
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
  -subj "/CN=bao" -keyout server.key -out server.csr 2>/dev/null
printf "subjectAltName=DNS:bao,DNS:localhost,IP:127.0.0.1\nextendedKeyUsage=serverAuth\n" > server.ext
openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 \
  -extfile server.ext -out server.pem 2>/dev/null

# 3. 서명이 끝난 CA 개인키와 중간 파일은 지운다. 서버 개인키는 openbao(100:1000)만 읽게 한다.
rm -f server.csr server.ext ca.srl ca.key
chown 100:1000 server.key server.pem ca.pem
chmod 0400 server.key
chmod 0444 server.pem ca.pem

ls -l /tls
openssl x509 -in server.pem -noout -subject -issuer -ext subjectAltName

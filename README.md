# Velog Dashboard V2 - 캐시 전용 서버 레포

> **Velog Dashboard의 서비스 종료 시각은 2026년 12월 31일 밤 11시입니다.** 이 저장소의 코드는 기록으로 남겨 둡니다.

> velog dashboard v2 를 위한 cache only 서버의 배포 버전 관리 레포 <br />
> Redis Main-Sub 복제 세팅 환경, Docker & Shell script

## 프로젝트 구조

```shell
.
├── config/                    # Redis 설정 파일
│   ├── redis-main.conf        # Redis Main 서버 설정
│   └── redis-sub.conf         # Redis Sub 서버 설정
├── data/                      # 데이터 저장 디렉토리 (버전관리 대상 아님)
│   ├── redis-main/            # Redis Main 데이터
│   └── redis-sub/             # Redis Sub 데이터
├── examples/                  # Python 클라이언트 예제
│   ├── __init__.py
│   ├── client.py              # Redis 클라이언트 구현
│   └── test.py                # Python 테스트 스크립트
├── docker-compose.yaml        # Docker 서비스 정의
├── run.sh                     # 서비스 시작 스크립트
└── test.sh                    # Redis 테스트 스크립트
```

## 시스템 구성

### Redis 서버

- **redis-main**: Main 서버 (포트: 6379)
- **redis-sub**: Sub 서버 (포트: 6380)
- Main -> Sub 데이터 실시간 복제
- ***TBD: 추후 도입될 PLG stack 을 위해, 메트릭 전용 exporter 만 사전 세팅***


## 핵심 설정 파일 상세

### config/redis-main.conf

```conf
# Main 서버 설정
port 6379
requirepass ${REDIS_PASSWORD}
masterauth ${REDIS_PASSWORD}

# 데이터 저장
save 900 1
save 300 10
save 60 10000

# 로깅
logfile /var/log/redis/redis-server.log
loglevel notice

# 메모리 정책
maxmemory-policy allkeys-lru
```

### config/redis-sub.conf

```conf
# Sub 서버 설정
port 6379
requirepass ${REDIS_PASSWORD}
masterauth ${REDIS_PASSWORD}

# Main 서버 연결
replicaof redis-main 6379

# 읽기 전용 모드
replica-read-only yes
```

## 환경 변수

프로젝트 루트에 `.env` 파일을 만들고 사용할 비밀번호를 직접 정해 넣어 주세요.

```bash
REDIS_PASSWORD=your_redis_password
```

## 실행 방법

### 1. 서비스 시작

```bash
# 권한 부여
chmod +x run.sh

# 서비스 시작
./run.sh
# ./run.sh [start|stop|restart|status|logs|backup|clean] 이 존재
```

또는 직접 Docker Compose 사용:

```bash
docker compose up -d
```

### 2. 서비스 상태 확인

```bash
docker compose ps
```

### 3. 로그 확인

```bash
# 전체 서비스 로그
./run.sh status
./run.sh logs

# 또는 docker compose 활용
docker compose logs

# 특정 서비스 로그
docker compose logs redis-main
docker compose logs redis-sub
```

### 4. 서비스 중지

```bash
./run.sh [stop|restart|clean]

docker compose down
```

## 테스트 방법

### 1. Bash 테스트 스크립트

```bash
# 권한 부여
chmod +x test.sh

# 테스트 실행
./test.sh

# 디버그 모드 (상세 로깅)
./test.sh --debug
```

### 2. Python 테스트

```bash
# Python 테스트 실행 (.env의 REDIS_PASSWORD를 환경 변수로 넘김)
set -a; source .env; set +a
python examples/test.py
```

## 테스트 항목

### Bash 스크립트 (test.sh)

- 컨테이너 상태 확인
- Redis 연결 테스트
- Main-Sub 복제 상태 확인
- 기본 캐싱 동작 (SET/GET)
- 데이터 동기화 테스트
- TTL(만료시간) 테스트
- 성능 테스트 (읽기/쓰기 속도)
- 캐시 만료 기능 테스트
- 메모리 사용량 확인
- 장애 복구 시나리오 테스트

### Python 스크립트 (examples/test.py)

- Redis 연결 테스트
- 기본 캐싱 동작
- TTL 설정 및 확인
- 카운터 증가 테스트
- 한글 데이터 처리 테스트
- Main-Sub 데이터 동기화 확인

## Python 클라이언트 사용법

아래 예시의 `your_redis_password`는 `.env`의 `REDIS_PASSWORD`에 정한 값으로 바꿔 씁니다.

### 기본 사용

```python
from examples.client import SimpleRedis

# Redis 연결
redis_client = SimpleRedis("localhost", 6379, "your_redis_password")

# 데이터 저장/조회
redis_client.set("key", "value")
result = redis_client.get("key")

# TTL 설정
redis_client.setex("temp_key", 60, "temporary_data")

# 카운터
count = redis_client.incr("counter")

# 연결 종료
redis_client.close()
```

### Redis CLI 직접 접근

```bash
# Master 서버 접근
docker exec -it redis-main redis-cli -a your_redis_password

# Slave 서버 접근
docker exec -it redis-sub redis-cli -a your_redis_password

# 복제 상태 확인
INFO replication

# 메모리 사용량 확인
INFO memory
```

## 미리 체크하는 트러블슈팅

### 1. 연결 실패

- 환경 변수 `.env` 파일 확인
- 컨테이너 상태 확인: `docker compose ps`
- 방화벽 설정 확인 (포트 6379, 6380)

### 2. 메모리 부족 *(이 부분은 실제 운영에서도 계속 유의)

- Redis 메모리 사용량 확인: `INFO memory`
- maxmemory 정책 조정
- 불필요한 키 정리


### 3. 설정 튜닝 (TBD)

```conf
# 메모리 최적화
maxmemory 256mb
maxmemory-policy allkeys-lru

# 네트워크 최적화
tcp-keepalive 300
timeout 0

# 디스크 I/O 최적화
save 900 1
save 300 10
save 60 10000
```

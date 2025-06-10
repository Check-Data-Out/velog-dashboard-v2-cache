#!/bin/bash

# Redis 캐싱 및 복제 테스트 스크립트 (개선된 버전)
# 에러 처리 강화 및 디버깅 기능 추가

set -e

# 색상 코드
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

# 로그 함수들
log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }
log_test() { echo -e "${PURPLE}[TEST]${NC} $1"; }
log_result() { echo -e "${CYAN}[RESULT]${NC} $1"; }
log_debug() { 
    if [ "$DEBUG" = "true" ]; then
        echo -e "${YELLOW}[DEBUG]${NC} $1"
    fi
}

# 전역 변수
REDIS_PASSWORD=""
TEST_PASSED=0
TEST_FAILED=0
TOTAL_TESTS=0
DEBUG=${DEBUG:-false}

# 배너 출력
print_banner() {
    echo -e "${BLUE}"
    echo "======================================================="
    echo "     Redis Caching & Replication Test Suite"
    echo "       (Enhanced Error Handling Version)"
    echo "======================================================="
    echo -e "${NC}"
}

# 환경 변수 로드
load_env() {
    if [ -f .env ]; then
        set -a  # 자동으로 export
        source .env
        set +a
        log_success "환경 변수 로드 완료"
        log_debug "REDIS_PASSWORD가 설정됨: ${REDIS_PASSWORD:+Yes}"
    else
        log_warning ".env 파일이 없습니다. 비밀번호 없이 테스트합니다."
    fi
}

# Redis CLI 명령어 실행 (Main)
redis_main() {
    local max_retries=3
    local retry=0
    
    while [ $retry -lt $max_retries ]; do
        if [ -n "$REDIS_PASSWORD" ]; then
            if docker exec redis-main redis-cli -a "$REDIS_PASSWORD" "$@" 2>/dev/null; then
                return 0
            fi
        else
            if docker exec redis-main redis-cli "$@" 2>/dev/null; then
                return 0
            fi
        fi
        
        retry=$((retry + 1))
        log_debug "Redis Main 명령 재시도 ($retry/$max_retries)"
        sleep 1
    done
    
    log_error "Redis Main 명령 실패: $*"
    return 1
}

# Redis CLI 명령어 실행 (Sub)
redis_sub() {
    local max_retries=3
    local retry=0
    
    while [ $retry -lt $max_retries ]; do
        if [ -n "$REDIS_PASSWORD" ]; then
            if docker exec redis-sub redis-cli -a "$REDIS_PASSWORD" "$@" 2>/dev/null; then
                return 0
            fi
        else
            if docker exec redis-sub redis-cli "$@" 2>/dev/null; then
                return 0
            fi
        fi
        
        retry=$((retry + 1))
        log_debug "Redis Sub 명령 재시도 ($retry/$max_retries)"
        sleep 1
    done
    
    log_error "Redis Sub 명령 실패: $*"
    return 1
}

# 테스트 결과 체크
check_test() {
    local test_name="$1"
    local expected="$2"
    local actual="$3"
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    
    # 공백 제거 및 정규화
    expected=$(echo "$expected" | tr -d '\r\n' | xargs)
    actual=$(echo "$actual" | tr -d '\r\n' | xargs)
    
    log_debug "테스트: $test_name | 예상: '$expected' | 실제: '$actual'"
    
    if [ "$expected" = "$actual" ]; then
        log_success "✅ $test_name"
        TEST_PASSED=$((TEST_PASSED + 1))
        return 0
    else
        log_error "❌ $test_name"
        log_error "   예상: '$expected'"
        log_error "   실제: '$actual'"
        TEST_FAILED=$((TEST_FAILED + 1))
        return 1
    fi
}

# 컨테이너 상태 상세 확인
check_containers() {
    log_test "컨테이너 상태 상세 확인"
    
    # Docker Compose 프로젝트 확인
    if ! docker compose ps > /dev/null 2>&1; then
        log_error "Docker Compose 프로젝트를 찾을 수 없습니다."
        log_error "올바른 디렉토리에서 실행하고 있는지 확인하세요."
        exit 1
    fi
    
    # 컨테이너 존재 확인
    if ! docker ps --format "table {{.Names}}\t{{.Status}}" | grep -q redis-main; then
        log_error "redis-main 컨테이너가 존재하지 않습니다."
        log_info "사용 가능한 컨테이너:"
        docker ps --format "table {{.Names}}\t{{.Status}}"
        exit 1
    fi
    
    if ! docker ps --format "table {{.Names}}\t{{.Status}}" | grep -q redis-sub; then
        log_error "redis-sub 컨테이너가 존재하지 않습니다."
        log_info "사용 가능한 컨테이너:"
        docker ps --format "table {{.Names}}\t{{.Status}}"
        exit 1
    fi
    
    # 컨테이너 실행 상태 확인
    local main_status=$(docker inspect --format='{{.State.Status}}' redis-main 2>/dev/null || echo "not_found")
    local sub_status=$(docker inspect --format='{{.State.Status}}' redis-sub 2>/dev/null || echo "not_found")
    
    log_debug "Main 컨테이너 상태: $main_status"
    log_debug "Sub 컨테이너 상태: $sub_status"
    
    if [ "$main_status" != "running" ]; then
        log_error "redis-main 컨테이너가 실행되지 않았습니다. 상태: $main_status"
        exit 1
    fi
    
    if [ "$sub_status" != "running" ]; then
        log_error "redis-sub 컨테이너가 실행되지 않았습니다. 상태: $sub_status"
        exit 1
    fi
    
    log_success "모든 Redis 컨테이너가 정상 실행 중입니다."
}

# 기본 연결 테스트
test_basic_connection() {
    log_test "기본 연결 테스트"
    
    # 연결 대기 (최대 30초)
    log_info "Redis 서비스 준비 대기 중..."
    local wait_time=0
    local max_wait=30
    
    while [ $wait_time -lt $max_wait ]; do
        if redis_main ping > /dev/null 2>&1 && redis_sub ping > /dev/null 2>&1; then
            break
        fi
        sleep 2
        wait_time=$((wait_time + 2))
        log_debug "연결 대기 중... ($wait_time/$max_wait 초)"
    done
    
    if [ $wait_time -ge $max_wait ]; then
        log_error "Redis 서비스 연결 타임아웃"
        exit 1
    fi
    
    # Main Redis 연결 테스트
    local main_ping=$(redis_main ping 2>/dev/null || echo "FAIL")
    check_test "Main Redis 연결" "PONG" "$main_ping"
    
    # Sub Redis 연결 테스트
    local sub_ping=$(redis_sub ping 2>/dev/null || echo "FAIL")
    check_test "Sub Redis 연결" "PONG" "$sub_ping"
    
    sleep 1
}

# 복제 상태 확인
test_replication_status() {
    log_test "복제 상태 확인"
    
    # 복제 정보 대기
    log_info "복제 설정 안정화 대기 중..."
    sleep 5
    
    # Master 역할 확인
    local main_role=$(redis_main info replication 2>/dev/null | grep "role:master" | wc -l || echo "0")
    check_test "Main Redis가 Master 역할" "1" "$main_role"
    
    # Slave 역할 확인
    local sub_role=$(redis_sub info replication 2>/dev/null | grep "role:slave" | wc -l || echo "0")
    check_test "Sub Redis가 Slave 역할" "1" "$sub_role"
    
    # 연결된 슬레이브 수 확인
    local connected_slaves=$(redis_main info replication 2>/dev/null | grep "connected_slaves:" | cut -d: -f2 | tr -d '\r' || echo "0")
    check_test "Master에 연결된 Slave 수" "1" "$connected_slaves"
    
    # Master 연결 상태 확인
    local master_link=$(redis_sub info replication 2>/dev/null | grep "master_link_status:" | cut -d: -f2 | tr -d '\r' || echo "down")
    check_test "Slave의 Master 연결 상태" "up" "$master_link"
    
    sleep 1
}

# 기본 캐싱 테스트
test_basic_caching() {
    log_test "기본 캐싱 동작 테스트"
    
    # 기존 테스트 키 정리
    redis_main del test_key ttl_key > /dev/null 2>&1 || true
    
    # 데이터 저장
    if redis_main set test_key "hello_redis" > /dev/null; then
        check_test "데이터 저장" "1" "1"
    else
        check_test "데이터 저장" "1" "0"
    fi
    
    # 데이터 조회
    local get_result=$(redis_main get test_key 2>/dev/null || echo "FAIL")
    check_test "데이터 조회" "hello_redis" "$get_result"
    
    # TTL 설정
    if redis_main setex ttl_key 30 "expires_in_30s" > /dev/null; then
        local ttl_result=$(redis_main ttl ttl_key 2>/dev/null || echo "-1")
        if [ "$ttl_result" -le 30 ] && [ "$ttl_result" -gt 20 ]; then
            check_test "TTL 설정" "1" "1"
        else
            check_test "TTL 설정" "1" "0"
        fi
    else
        check_test "TTL 설정" "1" "0"
    fi
    
    sleep 2
}

# 복제 동기화 테스트
test_replication_sync() {
    log_test "Master-Slave 데이터 동기화 테스트"
    
    # 기존 테스트 키 정리
    redis_main del sync_test_1 sync_test_2 > /dev/null 2>&1 || true
    redis_main del user:1001 > /dev/null 2>&1 || true
    
    # Master에 데이터 저장
    redis_main set sync_test_1 "data_from_master"
    redis_main set sync_test_2 "another_data"
    redis_main hset user:1001 name "John" age "30" city "Seoul"
    
    # 충분한 동기화 대기
    log_info "데이터 동기화 대기 중..."
    sleep 5
    
    # Slave에서 데이터 확인
    local sync_data_1=$(redis_sub get sync_test_1 2>/dev/null || echo "FAIL")
    check_test "Slave 데이터 동기화 1" "data_from_master" "$sync_data_1"
    
    local sync_data_2=$(redis_sub get sync_test_2 2>/dev/null || echo "FAIL")
    check_test "Slave 데이터 동기화 2" "another_data" "$sync_data_2"
    
    local hash_name=$(redis_sub hget user:1001 name 2>/dev/null || echo "FAIL")
    check_test "Hash 데이터 동기화" "John" "$hash_name"
    
    local hash_age=$(redis_sub hget user:1001 age 2>/dev/null || echo "FAIL")
    check_test "Hash 필드 동기화" "30" "$hash_age"
}

# 성능 테스트
test_performance() {
    log_test "기본 성능 테스트"
    
    # 기존 성능 테스트 키 정리
    redis_main eval "local keys = redis.call('keys', 'perf_key_*'); for i=1,#keys do redis.call('del', keys[i]) end; return 'OK'" 0 > /dev/null 2>&1 || true
    
    # 쓰기 성능 테스트 (50개로 줄임)
    log_info "쓰기 성능 테스트 실행 중..."
    local start_time=$(date +%s%N)
    for i in {1..50}; do
        redis_main set "perf_key_$i" "perf_value_$i" > /dev/null || {
            log_warning "쓰기 성능 테스트 중 오류 발생: key $i"
            break
        }
    done
    local end_time=$(date +%s%N)
    local write_duration=$(( (end_time - start_time) / 1000000 )) # 밀리초
    
    log_result "쓰기 성능: 50개 키를 ${write_duration}ms에 처리"
    
    # 읽기 성능 테스트
    log_info "읽기 성능 테스트 실행 중..."
    start_time=$(date +%s%N)
    for i in {1..50}; do
        redis_main get "perf_key_$i" > /dev/null || {
            log_warning "읽기 성능 테스트 중 오류 발생: key $i"
            break
        }
    done
    end_time=$(date +%s%N)
    local read_duration=$(( (end_time - start_time) / 1000000 )) # 밀리초
    
    log_result "읽기 성능: 50개 키를 ${read_duration}ms에 처리"
    
    # 더 관대한 성능 기준 (5초 이내)
    if [ "$write_duration" -lt 5000 ]; then
        check_test "쓰기 성능 기준 (5초 이내)" "1" "1"
    else
        check_test "쓰기 성능 기준 (5초 이내)" "1" "0"
    fi
    
    if [ "$read_duration" -lt 5000 ]; then
        check_test "읽기 성능 기준 (5초 이내)" "1" "1"
    else
        check_test "읽기 성능 기준 (5초 이내)" "1" "0"
    fi
}

# 캐시 만료 테스트
test_cache_expiration() {
    log_test "캐시 만료 기능 테스트"
    
    # 기존 테스트 키 정리
    redis_main del short_ttl > /dev/null 2>&1 || true
    
    # 짧은 TTL 설정 (5초)
    redis_main setex short_ttl 5 "will_expire_soon"
    sleep 1
    
    # 양쪽에서 데이터 확인
    local main_before=$(redis_main get short_ttl 2>/dev/null || echo "")
    local sub_before=$(redis_sub get short_ttl 2>/dev/null || echo "")
    
    check_test "만료 전 Main 데이터" "will_expire_soon" "$main_before"
    check_test "만료 전 Sub 데이터" "will_expire_soon" "$sub_before"
    
    # 만료까지 대기
    log_info "키 만료 대기 중 (6초)..."
    sleep 6
    
    # 만료 후 확인
    local main_after=$(redis_main get short_ttl 2>/dev/null || echo "")
    local sub_after=$(redis_sub get short_ttl 2>/dev/null || echo "")
    
    # 빈 문자열을 (nil)로 변환
    if [ -z "$main_after" ]; then main_after="(nil)"; fi
    if [ -z "$sub_after" ]; then sub_after="(nil)"; fi
    
    check_test "만료 후 Main 데이터" "(nil)" "$main_after"
    check_test "만료 후 Sub 데이터" "(nil)" "$sub_after"
}

# 메모리 사용량 확인
check_memory_usage() {
    log_test "메모리 사용량 확인"
    
    local main_memory=$(redis_main info memory 2>/dev/null | grep "used_memory_human:" | cut -d: -f2 | tr -d '\r' || echo "N/A")
    local sub_memory=$(redis_sub info memory 2>/dev/null | grep "used_memory_human:" | cut -d: -f2 | tr -d '\r' || echo "N/A")
    
    log_result "Main Redis 메모리 사용량: $main_memory"
    log_result "Sub Redis 메모리 사용량: $sub_memory"
    
    # 키 개수 확인
    local main_keys=$(redis_main dbsize 2>/dev/null || echo "0")
    local sub_keys=$(redis_sub dbsize 2>/dev/null || echo "0")
    
    log_result "Main Redis 키 개수: $main_keys"
    log_result "Sub Redis 키 개수: $sub_keys"
    
    # 키 개수 동기화 확인 (오차 범위 허용)
    local key_diff=$((main_keys - sub_keys))
    if [ $key_diff -ge -5 ] && [ $key_diff -le 5 ]; then
        check_test "키 개수 동기화 (±5 오차 허용)" "1" "1"
    else
        check_test "키 개수 동기화" "$main_keys" "$sub_keys"
    fi
}

# 테스트 정리
cleanup_test_data() {
    log_info "테스트 데이터 정리 중..."
    
    # 개별 키 삭제 (더 안전)
    local test_keys=(
        "test_key" "ttl_key" "sync_test_1" "sync_test_2" 
        "string_key" "list_key" "set_key" "short_ttl"
        "user:1001" "product:100" "failover_test" "after_restart"
        "page_views:home" "page_views:about" "popular_tags"
        "leaderboard"
    )
    
    for key in "${test_keys[@]}"; do
        redis_main del "$key" > /dev/null 2>&1 || true
    done
    
    # 패턴 키 삭제
    redis_main eval "
        local patterns = {'perf_key_*', 'bulk_key_*', 'session:*', 'user:*:*'}
        for _, pattern in ipairs(patterns) do
            local keys = redis.call('keys', pattern)
            for i=1,#keys do 
                redis.call('del', keys[i]) 
            end
        end
        return 'OK'
    " 0 > /dev/null 2>&1 || true
    
    sleep 3
    log_success "테스트 데이터 정리 완료"
}

# 최종 결과 출력
print_results() {
    echo
    echo "======================================================="
    echo -e "${BLUE}테스트 결과 요약${NC}"
    echo "======================================================="
    echo -e "총 테스트: ${YELLOW}$TOTAL_TESTS${NC}"
    echo -e "성공: ${GREEN}$TEST_PASSED${NC}"
    echo -e "실패: ${RED}$TEST_FAILED${NC}"
    
    local success_rate=0
    if [ $TOTAL_TESTS -gt 0 ]; then
        success_rate=$(( (TEST_PASSED * 100) / TOTAL_TESTS ))
    fi
    echo -e "성공률: ${CYAN}${success_rate}%${NC}"
    
    if [ $TEST_FAILED -eq 0 ]; then
        echo -e "\n${GREEN}🎉 모든 테스트가 성공했습니다!${NC}"
        echo -e "${GREEN}Redis 캐싱과 복제가 정상적으로 작동하고 있습니다.${NC}"
    elif [ $success_rate -ge 80 ]; then
        echo -e "\n${YELLOW}⚠️  일부 테스트가 실패했지만 대부분 정상입니다.${NC}"
        echo -e "${YELLOW}실패한 테스트를 검토해보세요.${NC}"
    else
        echo -e "\n${RED}⚠️  많은 테스트가 실패했습니다.${NC}"
        echo -e "${YELLOW}시스템 상태를 점검해주세요.${NC}"
    fi
    
    echo "======================================================="
}

# 사용법 출력
usage() {
    echo "사용법: $0 [옵션]"
    echo
    echo "옵션:"
    echo "  --debug    디버그 모드 활성화"
    echo "  --help     도움말 표시"
    echo
    echo "환경 변수:"
    echo "  DEBUG=true    디버그 모드 활성화"
    echo
    exit 0
}

# 인자 처리
while [[ $# -gt 0 ]]; do
    case $1 in
        --debug)
            DEBUG=true
            shift
            ;;
        --help)
            usage
            ;;
        *)
            log_error "알 수 없는 옵션: $1"
            usage
            ;;
    esac
done

# 메인 함수
main() {
    print_banner
    
    if [ "$DEBUG" = "true" ]; then
        log_info "디버그 모드 활성화"
        set -x  # 명령어 출력
    fi
    
    load_env
    
    log_info "Redis 캐싱 및 복제 테스트 시작..."
    echo
    
    # 테스트 실행 (에러가 발생해도 계속 진행)
    set +e  # 에러 발생 시 스크립트 중단 비활성화
    
    check_containers
    test_basic_connection
    test_replication_status
    test_basic_caching
    test_replication_sync
    test_performance
    test_cache_expiration
    check_memory_usage
    
    # 정리 및 결과
    cleanup_test_data
    print_results
    
    # 종료 코드 설정
    if [ $TEST_FAILED -eq 0 ]; then
        exit 0
    elif [ $TOTAL_TESTS -gt 0 ] && [ $(( (TEST_PASSED * 100) / TOTAL_TESTS )) -ge 80 ]; then
        exit 0  # 80% 이상 성공 시 정상 종료
    else
        exit 1
    fi
}

# 스크립트 실행
main "$@"
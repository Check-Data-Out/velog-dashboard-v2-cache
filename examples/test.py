import time
import sys
import os

sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.append(os.path.dirname(os.path.abspath(__file__)))
sys.path.append(os.path.dirname(os.path.abspath("./")))
from examples.client import SimpleRedis


def test_no_library():
    """라이브러리 없이 Redis 테스트"""
    print("=" * 50)

    # .env에서 비밀번호 읽기 (간단 버전)
    password = "your_redis_password"
    # try:
    #     with open(".env", "r") as f:
    #         for line in f:
    #             if line.startswith("REDIS_PASSWORD="):
    #                 password = line.split("=", 1)[1].strip()
    #                 break
    # except:
    #     pass

    # Redis 연결
    main_redis = SimpleRedis("localhost", 6379, password)
    sub_redis = SimpleRedis("localhost", 6380, password)

    try:
        # 1. 연결 테스트
        print("\n1️⃣  연결 테스트")
        main_ping = main_redis.ping()
        sub_ping = sub_redis.ping()
        print(f"Main PING: {main_ping}")
        print(f"Sub PING: {sub_ping}")

        if main_ping != "PONG" or sub_ping != "PONG":
            print("❌ 연결 실패")
            return False

        print("✅ 연결 성공")

        # 2. 기본 SET/GET 테스트
        print("\n2️⃣  기본 캐싱 테스트")
        test_key = "test:nolib:basic"
        test_value = "Hello from Pure Python!"

        # Main에 저장
        main_redis.set(test_key, test_value)
        print(f"Main에 저장: {test_key} = {test_value}")

        # Main에서 읽기
        main_result = main_redis.get(test_key)
        print(f"Main에서 읽기: {main_result}")

        # 복제 대기
        print("복제 대기 중...")
        time.sleep(2)

        # Sub에서 읽기
        sub_result = sub_redis.get(test_key)
        print(f"Sub에서 읽기: {sub_result}")

        if main_result == sub_result == test_value:
            print("✅ 복제 동기화 성공")
        else:
            print("❌ 복제 동기화 실패")

        # 3. TTL 테스트
        print("\n3️⃣  TTL 테스트")
        ttl_key = "test:nolib:ttl"
        main_redis.setex(ttl_key, 10, "만료될 데이터")

        ttl_value = main_redis.get(ttl_key)
        ttl_time = main_redis.ttl(ttl_key)

        print(f"TTL 키: {ttl_key}")
        print(f"값: {ttl_value}")
        print(f"남은 시간: {ttl_time}초")

        # 4. 카운터 테스트
        print("\n4️⃣  카운터 테스트")
        counter_key = "test:nolib:counter"

        for i in range(5):
            count = main_redis.incr(counter_key)
            print(f"카운터: {count}")

        time.sleep(1)
        sub_count = sub_redis.get(counter_key)
        print(f"Sub 카운터: {sub_count}")

        # 정리
        print("\n🧹 정리")
        main_redis.delete(test_key)
        main_redis.delete(ttl_key)
        main_redis.delete(counter_key)

        print("✅ 모든 테스트 완료!")
        return True

    except Exception as e:
        print(f"❌ 테스트 중 오류: {e}")
        return False

    finally:
        main_redis.close()
        sub_redis.close()


if __name__ == "__main__":
    print("Redis Test (with pure python code)")

    if test_no_library():
        print("\n🎉 테스트 성공!")
    else:
        print("\n❌ 테스트 실패")

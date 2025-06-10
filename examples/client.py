#!/usr/bin/env python3
"""
라이브러리 없이 순수 Python socket으로 Redis 테스트
Redis RESP 프로토콜 구현
"""

import socket


class SimpleRedis:
    """순수 Python으로 구현한 간단한 Redis 클라이언트"""

    def __init__(self, host="localhost", port=6379, password=None):
        self.host = host
        self.port = port
        self.password = password
        self.socket = None
        self.connect()

    def connect(self):
        """Redis 서버에 연결"""
        try:
            self.socket = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            self.socket.connect((self.host, self.port))

            # 비밀번호가 있으면 인증
            if self.password:
                self.auth(self.password)

            return True
        except Exception as e:
            print(f"연결 실패 ({self.host}:{self.port}): {e}")
            return False

    def send_command(self, *args):
        """Redis 명령어 전송 (RESP 프로토콜)"""
        # RESP 배열 형식으로 명령어 구성
        command = f"*{len(args)}\r\n"
        for arg in args:
            arg_str = str(arg)
            arg_bytes = arg_str.encode("utf-8")
            command += f"${len(arg_bytes)}\r\n{arg_str}\r\n"

        # 명령어 전송
        self.socket.send(command.encode())

        # 응답 수신
        return self.read_response()

    def read_response(self):
        """Redis 응답 읽기"""
        # 첫 번째 줄 읽기 (타입 표시자)
        first_line = self._read_line()

        if not first_line:
            return None

        type_indicator = first_line[0]
        content = first_line[1:]

        if type_indicator == "+":  # 단순 문자열
            return content
        elif type_indicator == "-":  # 에러
            raise Exception(content)
        elif type_indicator == ":":  # 정수
            return int(content)
        elif type_indicator == "$":  # 벌크 문자열
            length = int(content)
            if length == -1:
                return None
            if length == 0:
                self._read_line()  # 빈 줄 읽기
                return ""

            # 정확한 길이만큼 읽기
            data = self._read_bytes(length)
            self._read_line()  # 마지막 \r\n 읽기
            return data
        elif type_indicator == "*":  # 배열
            count = int(content)
            if count == -1:
                return None

            result = []
            for _ in range(count):
                result.append(self.read_response())
            return result

        return content

    def _read_line(self):
        """한 줄 읽기 (\r\n까지)"""
        line = b""
        while True:
            char = self.socket.recv(1)
            if not char:
                break
            if char == b"\r":
                next_char = self.socket.recv(1)
                if next_char == b"\n":
                    break
                else:
                    line += char + next_char
            else:
                line += char

        try:
            return line.decode("utf-8")
        except UnicodeDecodeError:
            return line.decode("latin-1")

    def _read_bytes(self, length):
        """정확한 바이트 수만큼 읽기"""
        data = b""
        while len(data) < length:
            chunk = self.socket.recv(length - len(data))
            if not chunk:
                break
            data += chunk

        try:
            return data.decode("utf-8")
        except UnicodeDecodeError:
            return data.decode("utf-8", errors="replace")

    # ====================================================== #
    # command call
    # ====================================================== #

    def auth(self, password):
        """Redis 인증"""
        return self.send_command("AUTH", password)

    def ping(self):
        """PING 명령어"""
        return self.send_command("PING")

    def set(self, key, value):
        """SET 명령어"""
        return self.send_command("SET", key, value)

    def get(self, key):
        """GET 명령어"""
        return self.send_command("GET", key)

    def setex(self, key, seconds, value):
        """SETEX 명령어 (TTL 설정)"""
        return self.send_command("SETEX", key, seconds, value)

    def ttl(self, key):
        """TTL 명령어"""
        return self.send_command("TTL", key)

    def incr(self, key):
        """INCR 명령어"""
        return self.send_command("INCR", key)

    def delete(self, key):
        """DEL 명령어"""
        return self.send_command("DEL", key)

    def close(self):
        """연결 종료"""
        if self.socket:
            self.socket.close()

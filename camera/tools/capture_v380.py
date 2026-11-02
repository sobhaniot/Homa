"""دریافت محلی V380 قدیمی؛ قرارداد پیام از vendor/v380-legacy/v380/v380.cpp."""
import argparse
import getpass
import json
import pathlib
import secrets
import socket
import struct
import time
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

ROOT = pathlib.Path(__file__).resolve().parents[1]

def encrypt(data, key):
    operation = Cipher(algorithms.AES(key), modes.ECB()).encryptor()
    return operation.update(data) + operation.finalize()

def exact(connection, count):
    result = bytearray()
    while len(result) < count:
        block = connection.recv(count-len(result))
        if not block:
            raise EOFError("Camera closed connection")
        result.extend(block)
    return bytes(result)

def main(password_override=None, username_override=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ip', default='192.168.1.14')
    parser.add_argument('--id', type=int, default=24455575)
    parser.add_argument('--username', default='admin')
    parser.add_argument('--empty-password', action='store_true')
    parser.add_argument('--seconds', type=int, default=15)
    parser.add_argument('--profile', choices=('legacy','modern'), default='legacy')
    args = parser.parse_args()
    # رمز در خط فرمان، گزارش یا فایل ذخیره نمی‌شود.
    password = password_override if password_override is not None else ('' if args.empty_password else getpass.getpass('Camera password: '))
    if username_override is not None:
        args.username = username_override
    plain = password.encode()
    plain += bytes(16-len(plain)%16)
    random_key = secrets.token_hex(8).encode()
    encrypted = random_key + encrypt(encrypt(plain, b'macrovideo+*#!^@'), random_key)
    if len(encrypted) > 64:
        raise ValueError('Password too long for this protocol')
    request = bytearray(256 if args.profile == 'legacy' else 520)
    struct.pack_into('<IIBII', request, 0, 1167, 1022, 2, 1, args.id)
    if args.profile == 'modern':
        struct.pack_into('<IIBII', request, 0, 1167, 120, 31, 1, args.id)
    user = args.username.encode()
    request[49:49+len(user)] = user
    request[81:81+len(encrypted)] = encrypted
    with socket.create_connection((args.ip,8800),timeout=5) as auth:
        auth.sendall(request)
        response = exact(auth,256)
    command, result = struct.unpack_from('<II', response)
    print('Auth command:',command,'result:',result, flush=True)
    if command != 1168 or result != 1001:
        raise SystemExit('Authentication rejected; camera credentials required.')
    version = response[12]
    ticket = struct.unpack_from('<I',response,13)[0]
    print('Device version:',version,flush=True)
    if version > 30:
        raise SystemExit('Encrypted media version requires newer decoder')
    with socket.create_connection((args.ip,8800),timeout=5) as stream:
        login = bytearray(256)
        struct.pack_into('<IIIHI', login,0,301,args.id,0,20,ticket)
        struct.pack_into('<II',login,22,4096,1)
        stream.sendall(login)
        reply = stream.recv(412)
        if len(reply) < 18:
            reply += exact(stream,18-len(reply))
        command,status = struct.unpack_from('<Ii',reply)
        print('Stream:',command,status,'size:',struct.unpack_from('<II',reply,10),flush=True)
        if command != 401 or status not in (402,1001):
            raise SystemExit('Stream login rejected')
        start = bytearray(256)
        struct.pack_into('<II',start,0,303,status)
        stream.sendall(start)
        output = ROOT/'reports'/'capture.h264'
        frames = 0
        fragments = bytearray()
        until = time.monotonic()+args.seconds
        with output.open('wb') as file:
            while time.monotonic()<until:
                header = exact(stream,12)
                if header[0] != 0x7f:
                    continue
                total,index,size = struct.unpack_from('<HHH',header,3)
                payload = exact(stream,size)
                if header[1] not in (0,1):
                    continue
                if index == 0:
                    fragments.clear()
                fragments.extend(payload)
                if index == total-1:
                    data = bytes(fragments)
                    # برخی نسخه‌ها پیش از دادهٔ H264 سرآیند ۱۶ بایتی دارند.
                    if data[16:20] == b'\0\0\0\1':
                        data = data[16:]
                    file.write(data)
                    frames += 1
        print('Saved frames:',frames,'bytes:',output.stat().st_size,flush=True)

if __name__ == '__main__':
    main()

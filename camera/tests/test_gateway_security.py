"""آزمون‌های احراز اصالت پیام با کلید ساختگی؛ بدون شبکه یا تصویر خانه."""
import base64
import json
from pathlib import Path
import secrets
import sys
import time
import unittest
root=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(root/'vendor'/'python-packages'),str(root/'apps'/'gateway')]
from gateway import Gateway

class GatewaySecurityTests(unittest.TestCase):
    def setUp(self):
        self.gateway=Gateway({'key':base64.b64encode(secrets.token_bytes(32)).decode(),'cameras':[]})
    def packet(self, request, aad=b'homa-camera-v1:request'):
        nonce=secrets.token_bytes(12)
        return base64.b64encode(nonce+self.gateway.aes.encrypt(nonce,json.dumps(request).encode(),aad)).decode()
    def request(self):
        return {'rid':secrets.token_hex(16),'viewer':secrets.token_hex(16),'op':'catalog','ts':time.time()}
    def test_authenticated_request_is_accepted(self):
        request=self.request()
        self.assertEqual(self.gateway.open(self.packet(request)),request)
    def test_replayed_request_is_rejected(self):
        packet=self.packet(self.request())
        self.gateway.open(packet)
        with self.assertRaises(ValueError):
            self.gateway.open(packet)
    def test_old_request_is_rejected(self):
        request=self.request()
        request['ts']-=60
        with self.assertRaises(ValueError):
            self.gateway.open(self.packet(request))
    def test_tampered_ciphertext_is_rejected(self):
        raw=bytearray(base64.b64decode(self.packet(self.request())))
        raw[-1]^=1
        with self.assertRaises(Exception):
            self.gateway.open(base64.b64encode(raw).decode())
    def test_response_cannot_be_reflected_as_request(self):
        with self.assertRaises(Exception):
            self.gateway.open(self.packet(self.request(),b'homa-camera-v1:response'))
    def test_reply_is_encrypted_and_bound_to_request(self):
        request=self.request()
        raw=base64.b64decode(self.gateway.answer(request))
        reply=json.loads(self.gateway.aes.decrypt(raw[:12],raw[12:],b'homa-camera-v1:response'))
        self.assertEqual(reply['rid'],request['rid'])
        self.assertEqual(reply['cameras'],[])

if __name__=='__main__':
    unittest.main()

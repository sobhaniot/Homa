"""کانال فرمان احرازاصالت‌شده؛ کلید خصوصی هر نمایشگر خارج از MQTT نگه‌داری می‌شود."""
import argparse
import base64
import json
import math
import os
from pathlib import Path
import re
import secrets
import sqlite3
import sys
import threading
import time

dependencies=Path(__file__).parent/'push-deps'
if dependencies.is_dir():sys.path.insert(0,str(dependencies))
from cryptography.hazmat.primitives.ciphers.aead import AESGCM


class RemoteControl:
    def __init__(self, directory, installation, apply, clock=time.time, catalog=None, power_history=None, motion=None):
        self.installation,self.apply,self.clock=installation,apply,clock
        self.catalog=catalog or (lambda:dict(modules=[]))
        self.power_history=power_history or (lambda:dict(events=[]))
        self.motion = motion
        self.lock=threading.RLock()
        target=Path(directory)/'remote-control.sqlite3'
        self.db=sqlite3.connect(target,check_same_thread=False)
        self.db.row_factory=sqlite3.Row
        if os.name!='nt':target.chmod(0o600)
        self.db.executescript('''PRAGMA journal_mode=WAL;
          CREATE TABLE IF NOT EXISTS devices(id TEXT PRIMARY KEY,key BLOB NOT NULL,enabled INTEGER NOT NULL DEFAULT 1);
          CREATE TABLE IF NOT EXISTS commands(device TEXT NOT NULL,rid TEXT NOT NULL,nonce TEXT NOT NULL,ts REAL NOT NULL,
            outcome TEXT NOT NULL,PRIMARY KEY(device,rid),UNIQUE(device,nonce));''')
        self.db.commit()

    def provision(self, device):
        if not re.fullmatch('[a-f0-9]{32}',device):raise ValueError('Invalid device')
        with self.lock:
            row=self.db.execute('SELECT key,enabled FROM devices WHERE id=?',(device,)).fetchone()
            if row and not row['enabled']:raise ValueError('Revoked device')
            key=bytes(row['key']) if row else secrets.token_bytes(32)
            self.db.execute('INSERT OR IGNORE INTO devices(id,key) VALUES (?,?)',(device,key));self.db.commit()
        return dict(version=1,installation=self.installation,device=device,key=base64.b64encode(key).decode())

    def revoke(self, device):
        with self.lock:
            self.db.execute('UPDATE devices SET enabled=0 WHERE id=?',(device,));self.db.commit()

    def aad(self, device, direction):
        return ('homa-control-v1:'+self.installation+':'+device+':'+direction).encode()

    def seal(self, device, key, value, direction):
        nonce=secrets.token_bytes(12)
        encrypted=AESGCM(key).encrypt(nonce,json.dumps(value,separators=(',',':'),ensure_ascii=False).encode(),self.aad(device,direction))
        return json.dumps(dict(v=1,device=device,nonce=base64.b64encode(nonce).decode(),box=base64.b64encode(encrypted).decode()),separators=(',',':'))

    def handle(self, payload, retained=False):
        # هر خطای قبل از احراز اصالت بی‌پاسخ است؛ مسیر بازتاب پیام برای مهاجم ایجاد نمی‌شود.
        if retained or len(payload)>16384:return None
        try:
            envelope=json.loads(payload);device=envelope['device']
            if envelope.get('v')!=1 or not isinstance(device,str) or not re.fullmatch('[a-f0-9]{32}',device):return None
            nonce=base64.b64decode(envelope['nonce'],validate=True)
            box=base64.b64decode(envelope['box'],validate=True)
            if len(nonce)!=12 or not 16<=len(box)<=12000:return None
            with self.lock:
                row=self.db.execute('SELECT key FROM devices WHERE id=? AND enabled=1',(device,)).fetchone()
                if not row:return None
                key=bytes(row['key'])
            data=json.loads(AESGCM(key).decrypt(nonce,box,self.aad(device,'request')))
            rid=data['rid'];stamp=data['ts']
            if not isinstance(rid,str) or not re.fullmatch('[a-f0-9]{32}',rid):return None
            if isinstance(stamp,bool) or not isinstance(stamp,(int,float)) or not math.isfinite(stamp) or abs(self.clock()-stamp)>30:return None
            if data.get('installation')!=self.installation or data.get('op') not in ('settings','probe','catalog','power_history','motion'):return None
        except Exception:return None
        with self.lock:
            # پیش از فرمان، مصرف شناسه روی دیسک قطعی است؛ پس از قطع برق خودکار تکرار نمی‌شود.
            if abs(self.clock()-stamp)>30 or self.db.execute('SELECT 1 FROM devices WHERE id=? AND enabled=1',(device,)).fetchone() is None:return None
            recent=self.db.execute('SELECT COUNT(*) FROM commands WHERE device=? AND ts>?',(device,self.clock()-5)).fetchone()[0]
            if recent>=10:return None
            try:
                self.db.execute('INSERT INTO commands VALUES (?,?,?,?,?)',(device,rid,nonce.hex(),self.clock(),'accepted'))
                self.db.execute('DELETE FROM commands WHERE ts<?',(self.clock()-86400,));self.db.commit()
            except sqlite3.IntegrityError:
                self.db.rollback();return None
            try:
                if data['op']=='probe':result=dict(ok=True)
                elif data['op']=='catalog':result=self.catalog()
                elif data['op']=='power_history':result=self.power_history()
                elif data['op']=='motion':
                    if not self.motion: raise ValueError('دزدگیر در دسترس نیست')
                    result = self.motion(data.get('data', {}))
                else:
                    module=data.get('module')
                    if not isinstance(module,str) or not re.fullmatch('[a-z0-9_-]{1,40}',module):raise ValueError('Invalid module')
                    command=data.get('data')
                    if not isinstance(command,dict):raise ValueError('Invalid command')
                    result=self.apply(module,command)
            except ValueError as error:result=dict(error=str(error))
            except Exception:result=dict(error='نتیجهٔ فرمان نامشخص است؛ خودکار تکرار نشد')
            self.db.execute('UPDATE commands SET outcome=? WHERE device=? AND rid=?',('rejected' if 'error' in result else 'sent',device,rid));self.db.commit()
        response=dict(rid=rid,ts=self.clock(),installation=self.installation,result=result)
        return device,self.seal(device,key,response,'response')


if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--directory',required=True);parser.add_argument('--installation',required=True)
    parser.add_argument('--device',required=True);parser.add_argument('--revoke',action='store_true');args=parser.parse_args()
    channel=RemoteControl(args.directory,args.installation,lambda *_:None)
    if args.revoke:channel.revoke(args.device)
    else:print(json.dumps(channel.provision(args.device)))

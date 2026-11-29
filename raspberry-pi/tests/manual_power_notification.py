"""فقط اجرای دستی با --send-test؛ هیچ قطعی مصنوعی در تاریخچه درج نمی‌کند."""
import argparse
import json
from pathlib import Path
import sys
import uuid
import sqlite3


def main():
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--send-test', action='store_true')
    group.add_argument('--status', action='store_true')
    args = parser.parse_args()
    if args.status:
        with sqlite3.connect('file:/var/lib/homa/push.sqlite3?mode=ro', uri=True) as db:
            rows = db.execute("SELECT state,error,attempts FROM deliveries WHERE json_extract(event,'$.id') LIKE 'power_test_%' ORDER BY created DESC LIMIT 5").fetchall()
            print(json.dumps(dict(deliveries=rows)))
        with sqlite3.connect('file:/var/lib/homa/homa.sqlite3?mode=ro', uri=True) as db:
            row = db.execute("SELECT value FROM settings WHERE key='power_heartbeat_v1'").fetchone()
            print(json.dumps(dict(heartbeat_initialized=bool(row), events=db.execute('SELECT COUNT(*) FROM power_events').fetchone()[0])))
        return
    sys.path.insert(0, '/opt/homa')
    from push_service import PushService
    push = PushService(Path('/var/lib/homa'))
    ident = 'power_test_'+uuid.uuid4().hex
    result = push.enqueue(dict(id=ident, module_id='system-power',
        title='آزمون گزارش خاموشی هما',
        body='این فقط آزمون اعلان است؛ قطعی واقعی رخ نداده و رخدادی در تاریخچه ثبت نشده است.'), ttl=300)
    print(json.dumps(dict(event_id=ident, queued=result['queued'], device_received=False)))


if __name__ == '__main__':
    main()

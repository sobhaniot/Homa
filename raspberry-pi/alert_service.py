"""قوانین هشدار مستقل از فرمان دستگاه؛ تاریخچهٔ تغییر وضعیت با ACK ویندوز."""
import json
import math
import re
import threading
import time
import uuid


LEVELS = {'info': 'اطلاع', 'warning': 'هشدار', 'critical': 'بحرانی'}


def power_duration(value):
    """فقط متن اعلان خواناتر می‌شود؛ مقدار ثانیهٔ ذخیره‌شده دست‌نخورده است."""
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value) or value < 0:
        return 'مدت نامشخص'
    seconds = round(value)
    parts = []
    for divisor, label in ((86400, 'روز'), (3600, 'ساعت'), (60, 'دقیقه'), (1, 'ثانیه')):
        amount, seconds = divmod(seconds, divisor)
        if amount:
            parts.append(str(amount)+' '+label)
    text = ' و '.join(parts) if parts else '۰ ثانیه'
    return text.translate(str.maketrans('0123456789', '۰۱۲۳۴۵۶۷۸۹'))+' (تقریبی)'


def number(value, low=-1e9, high=1e9):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value) or not low <= value <= high:
        raise ValueError('مقدار عددی هشدار نامعتبر است')
    return value


def validate_rule(raw, fields):
    if not isinstance(raw, dict):
        raise ValueError('قانون نامعتبر است')
    ident = raw.get('id') or uuid.uuid4().hex
    if not isinstance(ident, str) or not re.fullmatch('[a-zA-Z0-9_-]{1,64}', ident):
        raise ValueError('شناسهٔ قانون نامعتبر است')
    title = raw.get('name', '')
    if not isinstance(title, str) or not title.strip() or len(title) > 100:
        raise ValueError('نام هشدار لازم است')
    condition = raw.get('condition', 'above')
    if condition not in ('above', 'below', 'outside', 'offline') or raw.get('level', 'warning') not in LEVELS:
        raise ValueError('شرط یا سطح هشدار نامعتبر است')
    result = dict(id=ident, name=title.strip(), condition=condition, level=raw.get('level', 'warning'))
    for key, default in [('enabled', False), ('notify', True), ('notify_recovery', True)]:
        value = raw.get(key, default)
        if not isinstance(value, bool):
            raise ValueError('گزینهٔ هشدار باید روشن/خاموش باشد')
        result[key] = value
    for key, default, low, high in [('hold_seconds', 0, 0, 86400), ('repeat_seconds', 0, 0, 604800), ('offline_seconds', 300, 5, 604800)]:
        result[key] = number(raw.get(key, default), low, high)
    if 0 < result['repeat_seconds'] < 60:
        raise ValueError('فاصلهٔ تکرار صفر یا حداقل ۶۰ ثانیه باشد')
    if condition != 'offline':
        key = raw.get('field')
        if key not in fields:
            raise ValueError('فیلد هشدار باید عددی و در تعریف ماژول موجود باشد')
        result['field'] = key
        result['threshold'] = number(raw.get('threshold'))
        result['hysteresis'] = number(raw.get('hysteresis', 0), 0)
        if condition == 'outside':
            result['upper'] = number(raw.get('upper'))
            if result['upper'] <= result['threshold'] or result['hysteresis'] * 2 >= result['upper'] - result['threshold']:
                raise ValueError('بازه و هیسترسیس با هم سازگار نیستند')
    return result


class AlertService:
    def __init__(self, store, push, clock=time.time):
        self.store, self.push, self.clock = store, push, clock
        self.started = clock()
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self.run, daemon=True, name='homa-alerts')
        with store.lock:
            store.db.executescript('''
              CREATE TABLE IF NOT EXISTS alert_config(module_id TEXT PRIMARY KEY, revision INTEGER NOT NULL, rules TEXT NOT NULL);
              CREATE TABLE IF NOT EXISTS alert_runtime(rule_id TEXT PRIMARY KEY, pending REAL, event_id TEXT);
              CREATE TABLE IF NOT EXISTS alert_events(event_id TEXT PRIMARY KEY, rule_id TEXT NOT NULL, module_id TEXT NOT NULL,
                name TEXT NOT NULL, level TEXT NOT NULL, started REAL NOT NULL, resolved REAL, acknowledged REAL,
                value REAL, last_notice REAL NOT NULL, rule_json TEXT NOT NULL);
              CREATE TABLE IF NOT EXISTS alert_history(id INTEGER PRIMARY KEY AUTOINCREMENT, ts REAL NOT NULL,
                module_id TEXT NOT NULL, event_id TEXT NOT NULL, kind TEXT NOT NULL, payload TEXT NOT NULL,
                push_needed INTEGER NOT NULL DEFAULT 0, push_queued INTEGER NOT NULL DEFAULT 0);
              CREATE INDEX IF NOT EXISTS alert_history_module ON alert_history(module_id,id);
              CREATE TABLE IF NOT EXISTS alert_archive_clients(id TEXT PRIMARY KEY, acknowledged INTEGER NOT NULL DEFAULT 0,
                offered INTEGER NOT NULL DEFAULT 0, updated REAL NOT NULL);
            ''')
            # پس از خاموشی نمی‌توان فرض کرد شرط در تمام فاصله برقرار بوده است.
            store.db.execute('UPDATE alert_runtime SET pending=NULL')
            store.db.commit()

    def config(self, module):
        with self.store.lock:
            row = self.store.db.execute('SELECT * FROM alert_config WHERE module_id=?', (module,)).fetchone()
            return dict(revision=row['revision'], rules=json.loads(row['rules'])) if row else dict(revision=0, rules=[])

    def save(self, module, data, fields):
        if not isinstance(data, dict) or not isinstance(data.get('rules'), list) or len(data['rules']) > 30:
            raise ValueError('حداکثر ۳۰ قانون برای هر ماژول مجاز است')
        rules = [validate_rule(r, fields) for r in data['rules']]
        if len({r['id'] for r in rules}) != len(rules):
            raise ValueError('شناسهٔ قانون تکراری است')
        with self.store.lock:
            previous = self.config(module)
            if data.get('revision') != previous['revision']:
                raise ValueError('تنظیمات هشدار تغییر کرده؛ پنجره را دوباره باز کنید')
            other = self.store.db.execute('SELECT rules FROM alert_config WHERE module_id<>?', (module,)).fetchall()
            if {r['id'] for r in rules} & {r['id'] for row in other for r in json.loads(row['rules'])}:
                raise ValueError('شناسهٔ قانون متعلق به ماژول دیگری است')
            old = {r['id']: r for r in previous['rules']}
            new = {r['id']: r for r in rules}
            for ident, rule in old.items():
                if new.get(ident) != rule:
                    state = self.store.db.execute('SELECT event_id FROM alert_runtime WHERE rule_id=?', (ident,)).fetchone()
                    if state and state['event_id']:
                        self.resolve(state['event_id'], self.clock(), 'config_changed', False)
                    self.store.db.execute('DELETE FROM alert_runtime WHERE rule_id=?', (ident,))
            result = dict(revision=previous['revision']+1, rules=rules)
            self.store.db.execute('INSERT OR REPLACE INTO alert_config VALUES (?,?,?)', (module, result['revision'], json.dumps(rules)))
            self.store.db.commit()
            return result

    def record(self, event, kind, now, notify=False, reason=''):
        data = dict(event)
        data.update(kind=kind, ts=now, reason=reason)
        self.store.db.execute('INSERT INTO alert_history(ts,module_id,event_id,kind,payload,push_needed) VALUES (?,?,?,?,?,?)',
                              (now, event['module_id'], event['event_id'], kind, json.dumps(data, ensure_ascii=False), int(notify)))

    def resolve(self, event_id, now, reason='normal', notify=True):
        event = self.store.db.execute('SELECT * FROM alert_events WHERE event_id=? AND resolved IS NULL', (event_id,)).fetchone()
        if not event:
            return
        self.store.db.execute('UPDATE alert_events SET resolved=? WHERE event_id=?', (now, event_id))
        data = dict(event, resolved=now)
        rule = json.loads(event['rule_json'])
        self.record(data, 'resolved', now, notify and rule['notify'] and rule['notify_recovery'], reason)
        self.store.db.execute('UPDATE alert_runtime SET event_id=NULL,pending=NULL WHERE event_id=?', (event_id,))

    def evaluate(self, module, latest):
        now = self.clock()
        with self.store.lock:
            for rule in self.config(module['id'])['rules']:
                self.store.db.execute('INSERT OR IGNORE INTO alert_runtime(rule_id) VALUES (?)', (rule['id'],))
                state = self.store.db.execute('SELECT * FROM alert_runtime WHERE rule_id=?', (rule['id'],)).fetchone()
                event = self.store.db.execute('SELECT * FROM alert_events WHERE event_id=? AND resolved IS NULL', (state['event_id'],)).fetchone()
                if not module['enabled'] or not rule['enabled']:
                    if event:
                        self.resolve(event['event_id'], now, 'disabled', False)
                    self.store.db.execute('UPDATE alert_runtime SET pending=NULL WHERE rule_id=?', (rule['id'],))
                    continue
                fresh = latest is not None and 0 <= now - latest['ts'] <= module['timeout']
                value = None
                if rule['condition'] == 'offline':
                    age = now - (latest['ts'] if latest else self.started)
                    bad, clear = age >= rule['offline_seconds'], age < rule['offline_seconds']
                    value = max(0, age)
                else:
                    try:
                        value = json.loads(latest['payload'])[rule['field']] if fresh else None
                        # ماژول قدیمی گاهی عدد JSON را رشته می‌فرستد؛ فقط قالب عددی صریح پذیرفته می‌شود.
                        if isinstance(value, str) and re.fullmatch(r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?', value):
                            value = float(value)
                        value = number(value)
                    except (ValueError, TypeError, KeyError):
                        # دادهٔ کهنه/ناقص نه رفع وضعیت است، نه مجوز شروع هشدار عددی.
                        self.store.db.execute('UPDATE alert_runtime SET pending=NULL WHERE rule_id=?', (rule['id'],))
                        continue
                    threshold, hysteresis = rule['threshold'], rule['hysteresis']
                    if rule['condition'] == 'above':
                        bad, clear = value > threshold, value <= threshold-hysteresis
                    elif rule['condition'] == 'below':
                        bad, clear = value < threshold, value >= threshold+hysteresis
                    else:
                        bad = value < threshold or value > rule['upper']
                        clear = threshold+hysteresis <= value <= rule['upper']-hysteresis
                if event:
                    self.store.db.execute('UPDATE alert_events SET value=? WHERE event_id=?', (value, event['event_id']))
                    if clear:
                        self.resolve(event['event_id'], now)
                    elif rule['repeat_seconds'] and not event['acknowledged'] and now-event['last_notice'] >= rule['repeat_seconds']:
                        self.record(dict(event, value=value), 'reminder', now, rule['notify'])
                        self.store.db.execute('UPDATE alert_events SET last_notice=? WHERE event_id=?', (now, event['event_id']))
                elif bad:
                    pending = state['pending'] if state['pending'] is not None else now
                    self.store.db.execute('UPDATE alert_runtime SET pending=? WHERE rule_id=?', (pending, rule['id']))
                    if now-pending >= rule['hold_seconds']:
                        ident = uuid.uuid4().hex
                        self.store.db.execute('INSERT INTO alert_events VALUES (?,?,?,?,?,?,NULL,NULL,?,?,?)',
                            (ident, rule['id'], module['id'], rule['name'], rule['level'], now, value, now, json.dumps(rule)))
                        self.store.db.execute('UPDATE alert_runtime SET event_id=?,pending=NULL WHERE rule_id=?', (ident, rule['id']))
                        event = self.store.db.execute('SELECT * FROM alert_events WHERE event_id=?', (ident,)).fetchone()
                        self.record(event, 'raised', now, rule['notify'])
                else:
                    self.store.db.execute('UPDATE alert_runtime SET pending=NULL WHERE rule_id=?', (rule['id'],))
            self.store.db.commit()

    def acknowledge(self, ident):
        with self.store.lock:
            event = self.store.db.execute('SELECT * FROM alert_events WHERE event_id=?', (ident,)).fetchone()
            if not event:
                raise ValueError('هشدار پیدا نشد')
            if event['acknowledged'] is None:
                now = self.clock()
                self.store.db.execute('UPDATE alert_events SET acknowledged=? WHERE event_id=?', (now, ident))
                self.record(dict(event, acknowledged=now), 'acknowledged', now)
                self.store.db.commit()
        return dict(ok=True)

    def history(self, module='', after=0, limit=100, through=None):
        conditions, args = ['id>?'], [max(0, int(after))]
        if module:
            conditions.append('module_id=?'); args.append(module)
        if through is not None:
            conditions.append('id<=?'); args.append(int(through))
        with self.store.lock:
            rows = self.store.db.execute('SELECT * FROM alert_history WHERE '+' AND '.join(conditions)+' ORDER BY id LIMIT ?', args+[max(1,min(int(limit),500))]).fetchall()
            return [dict(id=r['id'], ts=r['ts'], module_id=r['module_id'], event_id=r['event_id'], kind=r['kind'], payload=r['payload']) for r in rows]

    def recent_history(self, limit=500):
        with self.store.lock:
            rows = self.store.db.execute('SELECT payload FROM alert_history ORDER BY id DESC LIMIT ?', (max(1, min(int(limit), 500)),)).fetchall()
            return [json.loads(row['payload']) for row in rows]

    def events(self, module=''):
        with self.store.lock:
            rows = self.store.db.execute('SELECT * FROM alert_events '+('WHERE module_id=? ' if module else '')+'ORDER BY started DESC LIMIT 100', (module,) if module else ()).fetchall()
            return [dict(r) for r in rows]

    def dispatch(self):
        # ثبت رخداد و outbox در یک تراکنش است؛ enqueue با شناسهٔ پایدار قابل تکرار است.
        with self.store.lock:
            row = self.store.db.execute('SELECT * FROM alert_history WHERE push_needed=1 AND push_queued=0 ORDER BY id LIMIT 1').fetchone()
        if not row:
            return
        lifetime = 86400 if row['module_id'] == 'system-power' else 900
        if row['module_id'] == 'system-motion':
            lifetime = 30
        if self.clock()-row['ts'] > lifetime:
            with self.store.lock:
                self.store.db.execute('UPDATE alert_history SET push_queued=1 WHERE id=?', (row['id'],)); self.store.db.commit()
            return
        data = json.loads(row['payload'])
        prefix = 'رفع هشدار' if row['kind'] == 'resolved' else LEVELS[data['level']]
        sender = self.push()
        if not sender.sender.configured:
            return
        body = 'ماژول: '+row['module_id']+' · مقدار: '+str(data['value'])
        if row['module_id'] == 'system-motion':
            body = 'در حالت آلارم، حرکت در ورودی GPIO18 تشخیص داده شد.'
            with self.store.lock:
                image = self.store.db.execute('SELECT jpeg FROM motion_images WHERE id=?',
                    (data['event_id'],)).fetchone()
            if image:
                from push_service import motion_thumbnail
                thumbnail = motion_thumbnail(bytes(image['jpeg']))
            else:
                thumbnail = None
        if row['module_id'] == 'system-power':
            duration = data.get('duration_seconds')
            body = 'رزبری دوباره روشن شد؛ خاموشی احتمالی: '+power_duration(duration)+'؛ علت قطع برق قطعی نیست.'
        notification = dict(id='alert_'+str(row['id'])+'_'+data['event_id'], module_id=row['module_id'],
            title=(prefix+' · '+data['name'])[:150], body=body)
        if row['module_id'] == 'system-motion' and thumbnail:
            notification['image'] = thumbnail
        if row['module_id'] == 'system-motion' and data.get('reason') == 'motion_repeat':
            notification['silent'] = True
        sender.enqueue(notification, ttl=max(1,int(lifetime-(self.clock()-row['ts']))))
        with self.store.lock:
            self.store.db.execute('UPDATE alert_history SET push_queued=1 WHERE id=?', (row['id'],)); self.store.db.commit()

    def archive(self, action, data):
        consumer = data.get('consumer', '')
        if not isinstance(consumer, str) or not re.fullmatch('[a-zA-Z0-9_-]{1,80}', consumer):
            raise ValueError('شناسهٔ آرشیو نامعتبر است')
        with self.store.lock:
            if action == 'register':
                self.store.db.execute('INSERT OR IGNORE INTO alert_archive_clients(id,updated) VALUES (?,?)', (consumer,self.clock()))
                high = self.store.db.execute("SELECT COALESCE((SELECT seq FROM sqlite_sequence WHERE name='alert_history'),0)").fetchone()[0]
                self.store.db.commit()
                return dict(stream_id=self.store.setting('installation'), through=high)
            row = self.store.db.execute('SELECT * FROM alert_archive_clients WHERE id=?', (consumer,)).fetchone()
            if not row:
                raise ValueError('ابتدا آرشیو هشدار را ثبت کنید')
            if action == 'page':
                after, through = int(data.get('after',0)), int(data.get('through',0))
                if after < 0 or through < after:
                    raise ValueError('بازه نامعتبر است')
                items = self.history(after=after, through=through, limit=data.get('limit',200))
                cursor = items[-1]['id'] if items else after
                self.store.db.execute('UPDATE alert_archive_clients SET offered=MAX(offered,?),updated=? WHERE id=?', (cursor,self.clock(),consumer))
                self.store.db.commit()
                return dict(stream_id=self.store.setting('installation'),items=items,next_after=cursor)
            cursor = data.get('after')
            if data.get('stream_id') != self.store.setting('installation') or isinstance(cursor,bool) or not isinstance(cursor,int) or not 0 <= cursor <= row['offered']:
                raise ValueError('تأیید دریافت نامعتبر است')
            self.store.db.execute('UPDATE alert_archive_clients SET acknowledged=MAX(acknowledged,?),updated=? WHERE id=?', (cursor,self.clock(),consumer))
            # تاریخچهٔ تأییدنشده هرگز حذف نمی‌شود؛ رخدادهای فعال جدا باقی می‌مانند.
            minimum = self.store.db.execute('SELECT MIN(acknowledged) FROM alert_archive_clients').fetchone()[0]
            self.store.db.execute('DELETE FROM alert_history WHERE id<=? AND ts<? AND (push_needed=0 OR push_queued=1)', (minimum,self.clock()-30*86400))
            self.store.db.execute('DELETE FROM alert_events WHERE resolved IS NOT NULL AND resolved<? AND NOT EXISTS (SELECT 1 FROM alert_history WHERE alert_history.event_id=alert_events.event_id)', (self.clock()-30*86400,))
            self.store.db.commit()
            return dict(ok=True)

    def run(self):
        while not self.stop.is_set():
            try:
                modules = self.store.modules()
                for module in modules:
                    self.evaluate(module, self.store.latest(module['id']))
                with self.store.lock:
                    for event in self.store.db.execute('SELECT * FROM alert_events WHERE resolved IS NULL').fetchall():
                        if event['module_id'] not in {m['id'] for m in modules}:
                            self.resolve(event['event_id'], self.clock(), 'module_removed', False)
                    self.store.db.commit()
                self.dispatch()
            except Exception as error:
                print('Alerts:', type(error).__name__, flush=True)
            self.stop.wait(2)

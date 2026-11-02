"""آزمون هشدار با ساعت و سنسور ساختگی؛ بدون فرمان یا اعلان به دستگاه واقعی."""
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from server import Store, validate_module
from alert_service import AlertService, validate_rule


class AlertsTests(unittest.TestCase):
    def setUp(self):
        self.folder=tempfile.TemporaryDirectory()
        self.store=Store(Path(self.folder.name)/'db.sqlite3')
        self.store.set_setting('installation','test-installation')
        self.module=self.store.save_module(dict(id='fridge',name='آزمون',route='local',request_topic='test/info',response_topic='test/result',polling=False,timeout=120))
        self.now=1000
        self.sent=[]
        self.sender=SimpleNamespace(sender=SimpleNamespace(configured=True),enqueue=lambda event,ttl:self.sent.append(event))
        self.alert=AlertService(self.store,lambda:self.sender,lambda:self.now)

    def tearDown(self):
        self.store.db.close();self.folder.cleanup()

    def save(self, **extra):
        rule=dict(id='temperature',name='دمای یخچال',field='TempIn',threshold=10,hysteresis=1,condition='above',enabled=True)
        rule.update(extra)
        current=self.alert.config('fridge')
        return self.alert.save('fridge',dict(revision=current['revision'],rules=[rule]),{'TempIn'})

    def sample(self, value, age=0):
        self.alert.evaluate(self.module,dict(ts=self.now-age,payload=json.dumps(dict(TempIn=value))))

    def test_default_disabled_and_validation(self):
        self.assertEqual(self.alert.config('fridge')['rules'],[])
        self.assertFalse(validate_rule(dict(name='آزمون',field='TempIn',threshold=4),{'TempIn'})['enabled'])
        for extra in [dict(threshold=True),dict(threshold=float('nan')),dict(field='IP'),dict(level='unknown'),dict(repeat_seconds=1),dict(condition='outside',threshold=0,upper=1,hysteresis=1)]:
            with self.assertRaises(ValueError):self.save(**extra)
        self.save(enabled=False);self.sample(50)
        self.assertEqual(self.alert.events(),[])

    def test_hold_hysteresis_repeat_ack_recovery(self):
        self.save(hold_seconds=10,repeat_seconds=60)
        self.sample(11);self.now+=5;self.sample(5);self.now+=5;self.sample(11)
        self.now+=9;self.sample(11);self.assertEqual(self.alert.events(),[])
        self.now+=1;self.sample(11);self.assertEqual(len(self.alert.events()),1)
        self.now+=60;self.sample(9.5)
        self.assertEqual([r['kind'] for r in self.alert.history()],['raised','reminder'])
        event=self.alert.events()[0]['event_id'];self.alert.acknowledge(event)
        self.now+=60;self.sample(11);self.assertEqual(len(self.alert.history()),3)
        self.sample(9);self.assertIsNotNone(self.alert.events()[0]['resolved'])
        self.assertEqual(self.alert.history()[-1]['kind'],'resolved')
        self.alert.dispatch();self.alert.dispatch();self.alert.dispatch()
        self.assertEqual(len(self.sent),3)
        self.alert.dispatch();self.assertEqual(len(self.sent),3)

    def test_stale_or_invalid_samples_do_not_raise_or_clear(self):
        self.save();self.sample(11,age=121);self.sample(True);self.sample(float('nan'))
        self.assertEqual(self.alert.events(),[])
        self.sample(11);self.sample(0,age=121)
        self.assertIsNone(self.alert.events()[0]['resolved'])

    def test_legacy_numeric_string(self):
        self.save();self.sample('11.5')
        self.assertEqual(self.alert.events()[0]['value'],11.5)
        self.sample('9');self.assertIsNotNone(self.alert.events()[0]['resolved'])

    def test_below_and_outside(self):
        self.save(condition='below');self.sample(9);self.sample(10.5)
        self.assertIsNone(self.alert.events()[0]['resolved'])
        self.sample(11);self.assertIsNotNone(self.alert.events()[0]['resolved'])
        self.save(condition='outside',threshold=2,upper=10)
        self.sample(12);self.sample(9.5)
        active=[e for e in self.alert.events() if e['resolved'] is None]
        self.assertEqual(len(active),1)
        self.sample(9);self.assertFalse(any(e['resolved'] is None for e in self.alert.events()))

    def test_offline_recovery(self):
        self.save(condition='offline',offline_seconds=20,hold_seconds=5)
        self.now+=19;self.alert.evaluate(self.module,None);self.assertEqual(self.alert.events(),[])
        self.now+=1;self.alert.evaluate(self.module,None)
        self.now+=5;self.alert.evaluate(self.module,None);self.assertEqual(len(self.alert.events()),1)
        self.sample(4);self.assertIsNotNone(self.alert.events()[0]['resolved'])

    def test_restart_does_not_replay_raise_or_keep_pending(self):
        self.save(hold_seconds=10);self.sample(11);self.now+=5
        self.alert=AlertService(self.store,lambda:self.sender,lambda:self.now)
        self.now+=5;self.sample(11);self.assertEqual(self.alert.events(),[])
        self.now+=10;self.sample(11)
        self.alert=AlertService(self.store,lambda:self.sender,lambda:self.now)
        self.sample(11);self.assertEqual(len(self.alert.events()),1)

    def test_edit_resolves_without_device_commands_or_push(self):
        self.save();self.sample(11);self.alert.dispatch();self.save(enabled=False)
        self.assertEqual(self.alert.history()[-1]['kind'],'resolved')
        self.alert.dispatch();self.assertEqual(len(self.sent),1)
        self.assertEqual(self.store.rows('messages'),[])
        with self.assertRaises(ValueError):self.alert.save('fridge',dict(revision=0,rules=[]),{'TempIn'})

    def test_archive_snapshot_ack_and_persistence(self):
        self.save();self.sample(11)
        self.alert.archive('register',dict(consumer='windows'))
        with self.assertRaises(ValueError):self.alert.archive('ack',dict(consumer='windows',after=1,stream_id='test-installation'))
        page=self.alert.archive('page',dict(consumer='windows',after=0,through=1,limit=100))
        self.assertEqual(len(page['items']),1)
        self.assertTrue(self.alert.archive('ack',dict(consumer='windows',after=1,stream_id='test-installation'))['ok'])
        self.alert=AlertService(self.store,lambda:self.sender,lambda:self.now)
        self.assertEqual(len(self.alert.events()),1)

    def test_no_unacknowledged_history_deletion(self):
        self.save();self.sample(11)
        self.now+=40*86400
        self.alert.archive('register',dict(consumer='windows'))
        self.alert.archive('ack',dict(consumer='windows',after=0,stream_id='test-installation'))
        self.assertEqual(len(self.alert.history()),1)


if __name__=='__main__':unittest.main()

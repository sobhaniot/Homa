import sqlite3
import threading
import unittest
from types import SimpleNamespace

from eleknow_archive import EleknowArchive


class EleknowRetentionTest(unittest.TestCase):
    def test_only_old_confirmed_images_are_deleted(self):
        archive = EleknowArchive.__new__(EleknowArchive)
        with sqlite3.connect(':memory:') as db:
            self.addCleanup(db.close)
            archive.store = SimpleNamespace(lock=threading.RLock(), db=db)
            db.executescript('''
                CREATE TABLE motion_images(id TEXT PRIMARY KEY, ts REAL);
                CREATE TABLE eleknow_uploads(id TEXT PRIMARY KEY, remote_id TEXT);
                INSERT INTO eleknow_uploads VALUES
                    ('old','old'), ('recent','recent'), ('pending',NULL), ('mismatch','other');
            ''')
            now = 1000000
            cutoff = now - archive.retention_seconds
            db.executemany('INSERT INTO motion_images VALUES (?,?)', [
                ('old', cutoff), ('recent', cutoff + 1), ('pending', cutoff - 1),
                ('mismatch', cutoff - 1), ('not_queued', cutoff - 1),
            ])
            self.assertEqual(archive.prune_uploaded(now), 1)
            self.assertEqual({r[0] for r in db.execute('SELECT id FROM motion_images')},
                             {'recent', 'pending', 'mismatch', 'not_queued'})
            self.assertEqual(db.execute('SELECT count(*) FROM eleknow_uploads').fetchone()[0], 4)
            self.assertEqual(archive.prune_uploaded(now), 0)

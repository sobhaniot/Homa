import sqlite3
import tempfile
import threading
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from drive_archive import DriveArchive


class DriveArchiveTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        db = sqlite3.connect(':memory:', check_same_thread=False)
        db.row_factory = sqlite3.Row
        self.addCleanup(db.close)
        self.store = SimpleNamespace(db=db, lock=threading.RLock())
        db.execute('CREATE TABLE motion_images(id TEXT PRIMARY KEY, jpeg BLOB, ts REAL DEFAULT 0)')
        self.drive = DriveArchive(self.store, Path(self.temp.name))

    def test_upload_multipart_and_retry(self):
        ident = 'a' * 32
        self.store.db.execute('INSERT INTO motion_images(id,jpeg) VALUES (?,?)', (ident, b'jpeg-original'))
        self.store.db.execute('INSERT INTO drive_uploads(id) VALUES (?)', (ident,))
        self.store.db.commit()
        self.drive.credentials.touch()
        with patch.object(self.drive, 'upload', side_effect=OSError()):
            self.drive.tick()
        row = self.store.db.execute('SELECT * FROM drive_uploads').fetchone()
        self.assertEqual(row['attempts'], 1)
        self.store.db.execute('UPDATE drive_uploads SET next_attempt=0')
        with patch.object(self.drive, 'upload', return_value='remote') as upload:
            self.drive.tick()
            upload.assert_called_once_with(ident, b'jpeg-original')
        self.assertEqual(self.store.db.execute('SELECT remote_id FROM drive_uploads').fetchone()[0], 'remote')

    def test_original_bytes_in_multipart(self):
        self.drive.folder = 'folder'
        with patch.object(self.drive, 'api', side_effect=[{'files': []}, {'id': 'remote'}]) as api:
            self.assertEqual(self.drive.upload('a' * 32, b'original-jpeg'), 'remote')
        self.assertIn(b'original-jpeg', api.call_args.args[1])

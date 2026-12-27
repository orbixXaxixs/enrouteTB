import unittest
from simulator import frame, records
class SimulatorTests(unittest.TestCase):
    def test_checksum(self):
        for line in records():
            body,check=line[1:-2].split(b'*')
            checksum=0
            for b in body: checksum^=b
            self.assertEqual(checksum,int(check,16))
    def test_alarm(self):
        self.assertIn(b'PFLAA,2,',list(records(alarm=True))[-1])
    def test_known(self):
        self.assertEqual(frame('ABC'),b'$ABC*40\r\n')

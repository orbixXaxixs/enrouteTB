# SPDX-License-Identifier: GPL-3.0-or-later
import datetime as dt
import unittest
import numpy as np
from publish import newest, colorize

class RadarTest(unittest.TestCase):
    def test_select_latest_valid(self):
        now=dt.datetime(2026,7,16,6,30,tzinfo=dt.timezone.utc)
        prefix="2026/07/16/OPERA/COMP/OPERA@20260716T"
        k=lambda t:prefix+t+"@0@RATE.h5"
        stamp,key=newest([k("0600"),k("0615"),k("0635"),prefix+"0625@0@DBZH.h5"],now)
        self.assertEqual(key,k("0615"))
        with self.assertRaises(ValueError):
            newest([k("0559"),k("0631")],now)
    def test_no_data_not_dry(self):
        rgba=colorize(np.array([[np.nan,0,0.2,3,30]],dtype=float))[0]
        self.assertGreater(rgba[0,3],0)
        self.assertEqual(rgba[1,3],0)
        self.assertGreater(rgba[2,3],0)
        self.assertNotEqual(tuple(rgba[3]),tuple(rgba[4]))

if __name__=="__main__":
    unittest.main()

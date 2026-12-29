import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("android_update", Path(__file__).resolve().parents[1] / ".github/scripts/android_update.py")
u = importlib.util.module_from_spec(spec)
spec.loader.exec_module(u)


class UpdateTest(unittest.TestCase):
    def setUp(self):
        self.old = dict(package=u.PACKAGE, versionCode=305190, signerSha256="a"*64,
                        minSdk=28, abis=["arm64-v8a"])
        self.new = self.old | {"versionCode": u.version_code(1, 1)}

    def test_update(self):
        u.validate(self.new, "a"*64, self.new["versionCode"])
        u.compare(self.old, self.new)

    def test_new_signer(self):
        changing = self.new | {"signerSha256": "b"*64}
        with self.assertRaisesRegex(ValueError, "Certificate mismatch"):
            u.compare(self.old, changing)
        u.compare(self.old, changing, allow_new_identity=True)
        with self.assertRaisesRegex(ValueError, "pinned"):
            u.validate(changing, "a"*64, changing["versionCode"])

    def test_downgrade_and_equal(self):
        for code in (305189, 305190):
            with self.assertRaisesRegex(ValueError, "must increase"):
                u.compare(self.old, self.new | {"versionCode": code})

    def test_wrong_package(self):
        wrong = self.new | {"package": "another.app"}
        with self.assertRaisesRegex(ValueError, "Package ID"):
            u.compare(self.old, wrong)
        with self.assertRaisesRegex(ValueError, "Wrong package"):
            u.validate(wrong, "a"*64, wrong["versionCode"])

    def test_abi_sdk(self):
        for change in ({"abis": ["x86_64"]}, {"minSdk": 29}):
            with self.assertRaises(ValueError):
                u.compare(self.old, self.new | change)
            with self.assertRaises(ValueError):
                u.validate(self.new | change, "a"*64, self.new["versionCode"])

    def test_version_allocation(self):
        self.assertGreater(u.version_code(2, 1), u.version_code(1, 99))
        self.assertGreater(u.version_code(1, 2), u.version_code(1, 1))
        for run, attempt in ((0, 1), (1, 0), (1, 100), (100_000_000, 1)):
            with self.assertRaises(ValueError):
                u.version_code(run, attempt)

    def test_stable_test_identity(self):
        old = self.old | {"package": u.STABLE_TEST_PACKAGE}
        new = self.new | {"package": u.STABLE_TEST_PACKAGE}
        u.validate(new, "a"*64, new["versionCode"], u.STABLE_TEST_PACKAGE)
        u.compare(old, new)
        with self.assertRaises(ValueError):
            u.validate(new, "a"*64, new["versionCode"])
        with self.assertRaises(ValueError):
            u.compare(self.old | {"package": u.TEST_PACKAGE}, new)
        with self.assertRaises(ValueError):
            u.compare(old, new | {"signerSha256": "b"*64})

    def test_invalid_fingerprint(self):
        with self.assertRaises(ValueError):
            u.fingerprint("unknown")

if __name__ == "__main__":
    unittest.main()

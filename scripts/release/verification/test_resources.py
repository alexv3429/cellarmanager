"""Offline release-safety tests. No Docker socket, Keychain or production data."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import resources as r


class Resources(unittest.TestCase):
    def setUp(self):
        registry = tempfile.TemporaryDirectory()
        self.addCleanup(registry.cleanup)
        self.root = Path(registry.name)
        self.path = self.root / ("a" * 32 + ".cid")
        self.cid = "b" * 64
        self.box = r.Sandbox(self.path)

    def test_existing_image_and_local_endpoint(self):
        helper = Path(__file__).parent.parent / "backup/Tools.swift"
        self.assertIn(f'let image = "{r.IMAGE}"', helper.read_text())
        self.assertEqual(r.ENDPOINT[-1], f"unix://{r.HOME}/.docker/run/docker.sock")
        with patch.object(r, "docker", return_value='{"unexpected":{}}'):
            with self.assertRaisesRegex(r.Blocked, "automatic image volumes"):
                r.image_check()
        with patch.object(r, "docker", side_effect=r.Blocked("missing image")):
            with self.assertRaisesRegex(r.Blocked, "missing image"):
                r.image_check()

    def test_host_pressure_and_disk(self):
        with patch.object(r, "command", return_value="4"):
            with self.assertRaisesRegex(r.Blocked, "memory pressure"):
                r.host_check(self.root)
        with patch.object(r, "command", side_effect=["2", "1"]), patch.object(r.time, "sleep"), \
                patch.object(r.os, "statvfs") as stats:
            stats.return_value.f_bavail = 0
            stats.return_value.f_frsize = 4096
            with self.assertRaisesRegex(r.Blocked, "Mac disk"):
                r.host_check(self.root)

    def test_vm_capacity_and_swap(self):
        required = r.MEMORY // 1024
        for memory, disk, swap in [(required-1, required, 0), (required, required-1, 0),
                                   (required, required, 1)]:
            probe = f"{memory}\n{disk}\n{r.MEMORY}\n{swap}"
            with patch.object(self.box, "run", return_value=probe), self.assertRaises(r.Blocked):
                self.box.check_vm()
        probe = f"{required}\n{required}\n{r.MEMORY}\n0"
        with patch.object(self.box, "run", return_value=probe):
            self.assertEqual(self.box.check_vm()["availableMiB"], r.MEMORY // r.MIB)

    def test_selective_create(self):
        def fake_create(*args):
            self.assertEqual(args[0], "create")
            for flag in ["--pull=never", "--network=none", "--read-only", "--rm",
                         "--log-driver=none", "--name", r.NAME, r.IMAGE, "/verify:" + r.SCRATCH]:
                self.assertIn(flag, args)
            self.assertFalse({"--mount", "--volume", "-v", "-p", "--publish"} & set(args))
            self.path.write_text(self.cid)
            return self.cid

        with patch.object(r, "docker", side_effect=fake_create), \
                patch.object(r, "identity", side_effect=r.Blocked("unsafe config")):
            with self.assertRaisesRegex(r.Blocked, "unsafe config"):
                self.box.start()

    def test_label_alone_never_confers_ownership(self):
        for kind in ("volume", "network", "ps"):
            calls = []
            def lookup(*args):
                calls.append(args[0])
                return self.cid if args[0] == kind else ""
            with patch.object(r, "docker", side_effect=lookup), self.assertRaises(r.Blocked):
                r.reclaim(self.root)
            self.assertLessEqual(set(calls), {"volume", "network", "ps"})

    def test_bad_receipts_and_unrelated_containers_fail_closed(self):
        for content in (self.cid[:12], self.cid):
            self.path.write_text(content)
            with patch.object(r, "containers", return_value={self.cid}), \
                    patch.object(r, "docker", return_value=json.dumps([{
                        "Id": self.cid, "Name": "/control", "Config": {}, "HostConfig": {}
                    }])) as docker, self.assertRaises(r.Blocked):
                r.release(self.path)
            self.assertTrue(self.path.exists())
            self.assertTrue(all(call.args[0] == "inspect" for call in docker.call_args_list))

    def test_incomplete_or_delayed_removal(self):
        self.path.write_text(self.cid)
        with patch.object(r, "containers", return_value={self.cid}), \
                patch.object(r, "identity", return_value={"State": {"Status": "created"}}), \
                patch.object(r.time, "monotonic", side_effect=[0, 6]), patch.object(r, "docker") as docker:
            with self.assertRaisesRegex(r.Blocked, "Cleanup incomplete"):
                r.release(self.path)
            docker.assert_called_once_with("rm", self.cid)
        self.assertTrue(self.path.exists())
        with patch.object(r, "containers", side_effect=[{self.cid}, {self.cid}, set()]), \
                patch.object(r, "identity", return_value={"State": {"Status": "running"}}), \
                patch.object(r.time, "sleep"), patch.object(r, "docker") as docker:
            r.release(self.path, current=self.cid)
            docker.assert_called_once_with("stop", "--timeout=10", self.cid, timeout=20)
        self.assertFalse(self.path.exists())

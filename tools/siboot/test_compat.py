#!/usr/bin/env python3
"""Host-side test for the iSH-to-siboot import adapter."""

import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import textwrap
import zipfile


def main():
    old_term = os.environ.get("TERM_PROGRAM")
    old_home = os.environ.get("SIBOOT_HOME")
    old_path = os.environ.get("PATH", "")
    root = Path(__file__).resolve().parent
    test_path = None

    try:
        os.environ["TERM_PROGRAM"] = "iSH"
        os.environ["SIBOOT_HOME"] = "/tmp/siboot-adapter-test"

        spec = importlib.util.spec_from_file_location(
            "siboot_ish_sitecustomize_test", root / "sitecustomize.py"
        )
        adapter = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(adapter)

        with tempfile.TemporaryDirectory() as temp:
            package = Path(temp) / "package" / "siboot"
            package.mkdir(parents=True)
            (package / "__init__.py").write_text("", encoding="utf-8")
            pairing = package / "pairing"
            pairing.mkdir()
            (pairing / "__init__.py").write_text("", encoding="utf-8")
            (pairing / "netinfo.py").write_text(
                textwrap.dedent(
                    '''
                    def route_address():
                        return "192.168.1.44"

                    def _broadcast(addr, mask):
                        return "192.168.1.255"

                    def discover():
                        return {"wifi": {"iface": "eth0", "addr": "10.0.2.15"},
                                "route": route_address(),
                                "interfaces": [{"name": "eth0"}], "how": "ifconfig"}

                    def wifi_joined():
                        return False
                    '''
                ),
                encoding="utf-8",
            )
            (package / "ashell.py").write_text(
                textwrap.dedent(
                    '''
                    import os
                    import subprocess

                    def is_ashell():
                        return os.environ.get("TERM_PROGRAM") == "a-Shell"

                    def app_name():
                        return "a-Shell"

                    def _run(args, timeout=10, data=None):
                        if not is_ashell():
                            return None
                        try:
                            return subprocess.run(
                                args, input=data, capture_output=True, timeout=timeout
                            ).returncode
                        except (OSError, subprocess.SubprocessError):
                            return None

                    def open_url(url, hidden_at=lambda: 0.0):
                        return False
                    '''
                ),
                encoding="utf-8",
            )

            # The real siboot package is imported from its versioned ZIP.
            zip_path = Path(temp) / "siboot.zip"
            with zipfile.ZipFile(zip_path, "w") as archive:
                archive.write(package / "__init__.py", "siboot/__init__.py")
                archive.write(package / "ashell.py", "siboot/ashell.py")
                archive.write(pairing / "__init__.py", "siboot/pairing/__init__.py")
                archive.write(pairing / "netinfo.py", "siboot/pairing/netinfo.py")

            bin_dir = Path(temp) / "bin"
            bin_dir.mkdir()
            helper = bin_dir / "ish-openurl"
            helper.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            helper.chmod(0o755)
            os.environ["PATH"] = str(bin_dir) + os.pathsep + old_path

            test_path = str(zip_path)
            sys.path.insert(0, test_path)
            for name in list(sys.modules):
                if name == "siboot" or name.startswith("siboot."):
                    del sys.modules[name]

            import siboot.ashell as ashell

            assert ashell.is_ashell() is True
            assert ashell.app_name() == "iSH"
            assert ashell._run([sys.executable, "-c", "pass"]) == 0
            assert ashell._run(["openurl", "example-app://open"]) == 0
            assert ashell.open_url("example-app://open") is True
            assert ashell._run(["siboot-command-that-does-not-exist"]) is None

            helper.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
            assert ashell.open_url("example-app://open") is False

            from siboot.pairing import netinfo

            assert netinfo.wifi_joined() is True
            network = netinfo.discover()
            assert network["wifi"]["iface"] == "route"
            assert network["wifi"]["addr"] == "192.168.1.44"
            assert network["wifi"]["broadcast"] == "192.168.1.255"

            print("siboot iSH adapter tests passed.")

    finally:
        if test_path in sys.path:
            sys.path.remove(test_path)
        for name in list(sys.modules):
            if name == "siboot" or name.startswith("siboot."):
                del sys.modules[name]
        for finder in list(sys.meta_path):
            if getattr(finder, "_siboot_ish_adapter", False):
                sys.meta_path.remove(finder)
        if old_term is None:
            os.environ.pop("TERM_PROGRAM", None)
        else:
            os.environ["TERM_PROGRAM"] = old_term
        if old_home is None:
            os.environ.pop("SIBOOT_HOME", None)
        else:
            os.environ["SIBOOT_HOME"] = old_home
        os.environ["PATH"] = old_path


if __name__ == "__main__":
    main()

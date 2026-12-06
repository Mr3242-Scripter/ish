"""Small runtime adapter allowing the a-Shell-targeted siboot package to run in iSH.

The upstream package keeps its a-Shell integration in siboot.ashell.  This
import hook changes only the host checks and app label when the process is an
iSH siboot launch; the rest of the upstream package and its updater stay intact.
"""
import importlib.abc
import importlib.machinery
import os
import sys


def _is_ish():
    return (
        os.environ.get("TERM_PROGRAM") == "iSH"
        and bool(os.environ.get("SIBOOT_HOME"))
    )


def _adapt(module):
    if not _is_ish():
        return

    original_run = module._run
    module.is_ashell = _is_ish
    module.app_name = lambda: "iSH"

    def run(args, timeout=10, data=None):
        if _is_ish() and args and args[0] == "openurl":
            args = ["ish-openurl", *args[1:]]
        return original_run(args, timeout=timeout, data=data)

    module._run = run


class _Loader:
    def __init__(self, loader):
        self._loader = loader

    def create_module(self, spec):
        create = getattr(self._loader, "create_module", None)
        return create(spec) if create is not None else None

    def exec_module(self, module):
        self._loader.exec_module(module)
        _adapt(module)

    def __getattr__(self, name):
        return getattr(self._loader, name)


class _Finder(importlib.abc.MetaPathFinder):
    _siboot_ish_adapter = True

    def find_spec(self, fullname, path=None, target=None):
        if fullname != "siboot.ashell" or not _is_ish():
            return None

        spec = importlib.machinery.PathFinder.find_spec(fullname, path)
        if spec is not None and spec.loader is not None:
            spec.loader = _Loader(spec.loader)
        return spec


if _is_ish() and not any(
    getattr(finder, "_siboot_ish_adapter", False) for finder in sys.meta_path
):
    sys.meta_path.insert(0, _Finder())

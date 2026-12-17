#!/usr/bin/env python3
# -*- coding: utf-8 -*-

# Thin launcher: the ODAT source lives in src/. Put it on sys.path so the
# modules' flat imports (e.g. "from Search import Search") keep working, then
# run the real entry point. The data folders (accounts/, resources/, conf/) are
# found relative to this file, so ODAT can be started from any directory.
import os, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "src"))

from odat_main import main

if __name__ == "__main__":
    main()

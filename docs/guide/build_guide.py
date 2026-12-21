#!/usr/bin/env python3
"""Thin wrapper delegating User Guide PDF builds to ~/Developer/BBCGameKit/Tools/build_guide.py."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SHARED = os.path.expanduser("~/Developer/BBCGameKit/Tools/build_guide.py")
if not os.path.exists(SHARED):
    sys.exit(f"Missing shared guide builder at {SHARED} (clone Redbreva/BBCGameKit to ~/Developer/BBCGameKit).")
os.execv(sys.executable, [sys.executable, SHARED, HERE, *sys.argv[1:]])

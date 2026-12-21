#!/usr/bin/env python3

# Modified from LiveCode Community. This copy, XT7-A's (was OXTB7, now
# XT7-A) (https://github.com/saracen36/XT7A), has changes by
# Seth Morrow (2026); see OpenXTalk-Beyond's history
# (github.com/SethMorrowSoftware/OpenXTalk-Beyond) for what
# changed.

# Copyright (c) 2009 Google Inc. All rights reserved.
# Use of this source code is governed by a BSD-style license that can be
# found in the LICENSE file.

import sys

# [[ Gyp customisation ]] Make sure we don't pull in a system Gyp
import os.path
sys.path.insert(0, os.path.join(os.path.dirname(sys.argv[0]), 'pylib'))
import gyp

if __name__ == '__main__':
  sys.exit(gyp.script_main())

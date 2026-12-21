#!/usr/bin/env python3
# Copyright (c) 2012 Google Inc. All rights reserved.
# Use of this source code is governed by a BSD-style license that can be
# found in the LICENSE file.

# Modified from LiveCode Community. This copy, XT7-A's (was OXTB7, now
# XT7-A) (https://github.com/saracen36/XT7A), has changes by
# Seth Morrow (2026), docmeth02 (2026), Mark Wieder (2026) and
# Emily-Elizabeth Howard (2026); see OpenXTalk-Beyond's
# history (github.com/SethMorrowSoftware/OpenXTalk-Beyond) for what
# changed.

""" Unit tests for the msvs.py file. """

import gyp.generator.msvs as msvs
import unittest
import io


class TestSequenceFunctions(unittest.TestCase):

  def setUp(self):
    self.stderr = io.StringIO()

  def test_GetLibraries(self):
    self.assertEqual(
      msvs._GetLibraries({}),
      [])
    self.assertEqual(
      msvs._GetLibraries({'libraries': []}),
      [])
    self.assertEqual(
      msvs._GetLibraries({'other':'foo', 'libraries': ['a.lib']}),
      ['a.lib'])
    self.assertEqual(
      msvs._GetLibraries({'libraries': ['-la']}),
      ['a.lib'])
    self.assertEqual(
      msvs._GetLibraries({'libraries': ['a.lib', 'b.lib', 'c.lib', '-lb.lib',
                                   '-lb.lib', 'd.lib', 'a.lib']}),
      ['c.lib', 'b.lib', 'd.lib', 'a.lib'])

if __name__ == '__main__':
  unittest.main()

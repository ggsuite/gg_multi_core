// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_multi_core/gg_multi_core.dart';
import 'package:test/test.dart';

void main() {
  group('Constants', () {
    test('ggUpdatedFilesCommitMessage is a gg commit', () {
      expect(ggUpdatedFilesCommitMessage, '#gg: updated gg files');
    });
  });
}

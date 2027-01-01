// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';

void main() {
  test('on-device chapter filter distinguishes device downloads', () {
    expect(
      matchesChapterOnDeviceFilter(filter: null, downloadedOnDevice: true),
      isTrue,
    );
    expect(
      matchesChapterOnDeviceFilter(filter: null, downloadedOnDevice: false),
      isTrue,
    );
    expect(
      matchesChapterOnDeviceFilter(filter: true, downloadedOnDevice: true),
      isTrue,
    );
    expect(
      matchesChapterOnDeviceFilter(filter: true, downloadedOnDevice: false),
      isFalse,
    );
    expect(
      matchesChapterOnDeviceFilter(filter: false, downloadedOnDevice: true),
      isFalse,
    );
    expect(
      matchesChapterOnDeviceFilter(filter: false, downloadedOnDevice: false),
      isTrue,
    );
  });
}

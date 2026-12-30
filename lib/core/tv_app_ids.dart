// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

/// Apps to offer on a TV that will open one but not say which it has, by the
/// parameter its spec takes one in. Only what a spec or the app's own maker
/// documents; anything else is typed.
const commonTvApps = <String, List<({String name, String value})>>{
  // Android TV opens whichever app claims a link.
  'app_link': [
    (name: 'Netflix', value: 'https://www.netflix.com/title'),
    (name: 'YouTube', value: 'https://www.youtube.com'),
    (name: 'Plex', value: 'plex://'),
  ],
  // Samsung's own ids.
  'app_id': [(name: 'Web browser', value: 'org.tizen.browser')],
};

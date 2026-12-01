Copied unchanged from https://github.com/thundernest/tb-web-ext-experiments (calendar/, commit b7f7cb3, by Philipp Kewisch and contributors).
License: Mozilla Public License 2.0 (see the header of each file).
Used only for tasks (the Task Widget): Thunderbird has no standard add-on API for calendars or tasks yet.
Registered in manifest.json: calendar_calendars, calendar_items, and calendar_provider (its startup registers the resource:// root the other two load their helpers from; this add-on does not provide a calendar).

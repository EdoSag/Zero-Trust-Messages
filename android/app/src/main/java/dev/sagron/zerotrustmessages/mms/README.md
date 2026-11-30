# MMS format code from the Android Open Source Project

The files in this folder read and write the format picture and group
messages (MMS) travel in. They come from the Android Open Source Project:
`frameworks/base`, folder `telephony/common/com/google/android/mms`.

- Copyright (C) 2007-2008 Esmertec AG and The Android Open Source Project.
- License: Apache License, Version 2.0 (`LICENSE-APACHE-2.0.txt` here).
  Each file keeps its own notice.
- Changed for ZT Messages: the package was renamed from
  `com.google.android.mms` to `dev.sagron.zerotrustmessages.mms`, and
  annotations that only exist inside the Android platform
  (`@UnsupportedAppUsage`) were removed. Each file says so at its top.
  `PduPersister` was left out: it needs parts of Android that apps can't
  use. ZT Messages saves messages with its own code (`MmsIncoming.kt`).

The rest of ZT Messages is under AGPL-3.0 (see `LICENSE` at the top of the
repository).

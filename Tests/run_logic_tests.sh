#!/bin/bash
# Run the in-memory SwiftData tests without an Xcode test target.
set -euo pipefail
cd "$(dirname "$0")/.."
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/CopyLuneLogic.XXXXXX")
trap 'rm -f "$work_dir/logic-tests"; rmdir "$work_dir"' EXIT

swiftc -parse-as-library -default-isolation MainActor \
  CopyLune/Models/{FileURLPayload,HistoryItem,HistoryItem+Content,HistoryItemSnapshot,HistoryRow,StoredFormat}.swift \
  CopyLune/Persistence/{BackupIndex,HistoryArchive,HistoryStoreLocation,LegacyHistoryImport,StoreBackup,StorageUsage}.swift \
  CopyLune/Settings/RecordingAccess.swift \
  CopyLune/Services/History/{HistoryManager,HistoryStore,HistoryRetention}.swift \
  CopyLune/Services/Clipboard/{ClipboardMonitor,ScreenshotSource,HistoryFiles,ClipboardImageFile}.swift \
  CopyLune/Services/Preview/{FileThumbnailService,HistoryPreviewCache,ImageThumbnailService}.swift \
  CopyLune/UI/HistoryPanel/{RichTextPreviewConverter,HistorySearch}.swift \
  Tests/LogicTests.swift -o "$work_dir/logic-tests"
"$work_dir/logic-tests"

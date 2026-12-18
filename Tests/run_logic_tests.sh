#!/bin/bash
# Run the in-memory SwiftData tests without an Xcode test target.
set -euo pipefail
cd "$(dirname "$0")/.."
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/ClipboardHistoryLogic.XXXXXX")
trap 'rm -f "$work_dir/logic-tests"; rmdir "$work_dir"' EXIT

swiftc -parse-as-library -default-isolation MainActor \
  ClipboardHistory/Models/{FileURLPayload,HistoryItem,HistoryItem+Content,HistoryItemSnapshot,HistoryRow,StoredFormat}.swift \
  ClipboardHistory/Persistence/{HistoryStoreLocation,LegacyHistoryImport,StoreBackup,StorageUsage}.swift \
  ClipboardHistory/Settings/RecordingAccess.swift \
  ClipboardHistory/Services/History/{HistoryManager,HistoryStore,HistoryRetention}.swift \
  ClipboardHistory/Services/Clipboard/{ClipboardMonitor,ScreenshotSource,HistoryFiles,ClipboardImageFile}.swift \
  ClipboardHistory/Services/Preview/{FileThumbnailService,HistoryPreviewCache,ImageThumbnailService}.swift \
  ClipboardHistory/UI/HistoryPanel/{RichTextPreviewConverter,HistorySearch}.swift \
  Tests/LogicTests.swift -o "$work_dir/logic-tests"
"$work_dir/logic-tests"

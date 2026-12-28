// Every profile's downloads, for the bridge: each change of each download, and pause, resume and cancel by token
// (CraEngine.h's browser:didUpdateDownload: and +controlDownload:action:).
#ifndef CRA_DOWNLOADS_H_
#define CRA_DOWNLOADS_H_

#include <cstdint>

namespace download {
class DownloadItem;
}

namespace cra {

// `removed`: Chrome is dropping the download from its list (an extension's chrome.downloads.erase, chrome://downloads'
// Remove); the item is deleted right after (GitHub #1382).
using DownloadUpdated = void (*)(download::DownloadItem* item, bool removed);

// Once Chrome is up: watches the downloads of every profile loaded now and later, off the record too.
void StartDownloads(DownloadUpdated updated);

// Opaque process-local identifier for a single DownloadItem. Stable across
// updates and removal, even when different managers use the same local ID.
// The UI thread owns both lookup and delivery. Zero is never controllable.
uint32_t DownloadToken(download::DownloadItem* item);

enum class DownloadControl { kPause, kResume, kCancel };
// False for unknown, retired and terminal downloads.
bool ControlDownload(uint32_t token, DownloadControl control);

}  // namespace cra

#endif  // CRA_DOWNLOADS_H_

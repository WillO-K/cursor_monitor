# Cursor Monitor

Unofficial macOS menu bar app for Cursor usage. Shows one pool at a time: Cursor Models, Other Models, or On-Demand spending.

Requires macOS 14+, Xcode 15+, and Cursor signed in on the same Mac.

## Build

```bash
git clone https://github.com/WillO-K/cursor-monitor.git
cd cursor-monitor
open CursorMonitor.xcodeproj
```

Run the CursorMonitor scheme in Xcode. Under Signing & Capabilities, choose your Team (Apple ID is fine).

Build Release and copy `CursorMonitor.app` to `/Applications` to keep it installed.

## Usage

Click the menu bar ring (C, O, or +). Use "Cycle to ..." or pick a pool from the list.

Open **Settings…** from the menu (⌘,) for the active pool picker and Launch at login.

Usage refreshes every 60 seconds, on wake from sleep, and when you choose Refresh Now.

Percent pools turn yellow from 80% and red from 95%. On-Demand shows dollar spend.

## Privacy

The app reads your Cursor access token from:

`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`

It sends that token to Cursor usage endpoints on `api2.cursor.sh` and `cursor.com`. The token is not stored by this app. Copy Diagnostics includes API status and response shape only, not your token.

## Disclaimer

Not affiliated with Cursor. These APIs are undocumented and may change. If usage stops updating, sign in to Cursor again or check [cursor.com/dashboard/spending](https://cursor.com/dashboard/spending).

## License

MIT. See [LICENSE](LICENSE).

## Troubleshooting

Token not found: confirm Cursor is running and you are signed in. You do not need to quit Cursor.

Icon missing: check the menu bar overflow. Quit duplicate copies in Activity Monitor.

Stale numbers: Cursor caches usage server-side. Wait for the next poll or hit Refresh Now.

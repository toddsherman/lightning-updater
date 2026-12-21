# Decisions

All choices below were made by the assistant and are open to review.

- **D1** (R1) Use a native SwiftUI application and Darwin UDP sockets. The manufacturer’s Wi-Fi protocol can be implemented directly, avoiding a Windows VM, drivers and external runtime dependencies.
- **D2** (R2) Bundle one unmodified image from the linked release folder for offline use. Pin the entire file’s SHA-256 and check its header, size and payload digest. Reject arbitrary files and automatic selection of newer releases to avoid accidental mismatches. The bundled Windows utility’s own sample is older.
- **D3** (R1, R2) Require a deliberate Wi-Fi connection, a successful version read, user confirmation of the target and a fresh matching read before writing. Bind to the local Wi-Fi interface to avoid using another network. Limit writes to older versions of the observed release family. Do not scan networks, change Wi-Fi, downgrade or automatically initiate a transfer.
- **D4** (R2) Follow the vendor’s request order and bounded retry behavior. Require matching acknowledgments. Separate an accepted transfer from verification of the running version so interruptions or reboot delays cannot look like confirmed success.
- **D5** (R3) Check the public AIT TOY folder from the app on launch and offer refresh. Look for a matching file in the newest release directory. Report newer releases separately from D2 so a listing cannot authorize a different installation. Keep offline installation available when the blaster network lacks internet.
- **D6** (R4) Publish the original code and documentation under MIT, matching the other macOS utilities. Fetch the checksum-pinned vendor file at build time instead of redistributing the firmware, Windows executable or a prebuilt bundle.

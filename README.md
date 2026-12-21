# Lightning Updater for Mac

A native SwiftUI app for updating the **40MAX × AIT TOY Lightning foam dart blaster** over its own Wi-Fi. [Read the story on todd.sh](https://todd.sh/blaster).

**One confirmed hardware update from 9.0.6 to 9.0.8.** The same Lightning reported `0.9.0.6` before installation and `0.9.0.8` afterward. Other hardware revisions and starting versions remain unverified. This is an independent project. An interrupted or incompatible update could leave the blaster unusable.

![Lightning Updater showing a device on 9.0.6 with 9.0.8 available](Docs/lightning-updater.png)

## Build on your Mac

You need macOS 14 or newer, Git and a Swift 6 toolchain. Install Apple’s Command Line Tools with `xcode-select --install` if needed. Build while you still have internet access.

```sh
git clone https://github.com/toddsherman/lightning-updater.git
cd lightning-updater
./Scripts/build.sh
open "Lightning Updater.app"
```

The build downloads the original firmware straight from the [AIT TOY 9.0.8 folder](https://drive.google.com/drive/folders/1EY2y024-QcXTzV-dgiPPsSxURgyLwPlv). It checks the file’s SHA-256 and includes the verified image in the locally signed app. If the download fails, put the original `fdpb_v908.bin.enc` in `Resources/` and run the build again.

On launch the app checks the [manufacturer’s firmware and tools folder](https://drive.google.com/drive/folders/1Y5qVu60JqbQBGBqzoPEOXsUU0fLGA-5B). You can refresh with the circular arrow. Newer releases appear as links. This build only installs 9.0.8, and installation works offline.

## First use

1. Start with one fully charged Lightning. Unload it, remove the magazine, engage the safety and keep it pointed in a safe direction. Leave the other units off.
2. Power it on. On your Mac, use **Wi-Fi Settings…** to join its network. The [40MAX guide](https://40max-airsoft.com/blogs/news/lightning-brushless-flywheel-foam-dart-blaster-v9-0-5-firmware-upgrade-full-auto-mode-is-here) lists the network as `lightning-xxxxxx` and the password as `lightningtech`. The suffix varies by device. The network may have no internet access.
3. Click **Check Version**. This reads the version without starting an update. If macOS asks, allow [Local Network access](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy), then retry the check if it timed out.
4. Compare the result with the blaster’s display. The utility represents 9.0.6 as `0.9.0.6`, for example. Stop if the model or version is unclear. The app permits updates from `0.9.0.0` through `0.9.0.7`. I chose that range as a precaution. Compatibility with each starting version remains unverified.
5. If the display and hardware match, choose **Install 9.0.8…** and review the confirmation. Leave the Mac awake, keep Wi-Fi connected and keep the blaster powered throughout. Do not close the lid, switch networks or force quit.
6. Wait for **9.0.8 verified**. Confirm the display reads 9.0.8 too. The version reply is expected to be `0.9.0.8`. For another unit, choose **Next Blaster** and repeat from step 1 with only that unit powered on.

## If something goes wrong

- **Couldn’t confirm the device** — Check that the Mac joined the correct Wi-Fi and received a 192.168.4.x address. Wait a few seconds, make sure no other updater is running, and check again. If needed, review **System Settings → Privacy & Security → Local Network**. The app leaves your Wi-Fi settings under your control.
- **Installation unconfirmed** — Keep the power on. If the Lightning restarts and disconnects Wi-Fi, rejoin that same unit’s network and click **Verify Version**. This only reads the current version. A lost final reply can occur even when the transfer completed. If you cannot verify the result, record the error and consult [40MAX support](https://40max-airsoft.com/blogs/news/lightning-brushless-flywheel-foam-dart-blaster-v9-0-5-firmware-upgrade-full-auto-mode-is-here) before attempting another installation. The app provides no rollback or recovery mode.
- **Update unavailable** — The app does not downgrade, reinstall or accept arbitrary images. Check the model and installed version.

## Sources and verification

- [40MAX](https://40max-airsoft.com/) and its [Windows update guide](https://40max-airsoft.com/blogs/news/lightning-brushless-flywheel-foam-dart-blaster-v9-0-5-firmware-upgrade-full-auto-mode-is-here). The guide describes 9.0.6.
- [AIT TOY downloads](https://drive.google.com/drive/folders/1Y5qVu60JqbQBGBqzoPEOXsUU0fLGA-5B) and [9.0.8 firmware and release notes](https://drive.google.com/drive/folders/1EY2y024-QcXTzV-dgiPPsSxURgyLwPlv).
- [Verification notes](Tests/README.md) explain the Windows reference, independent UDP simulator and hardware result. Run `./Scripts/test.sh` with Swift 6 and Python 3. The tests do not write to a device.

The build targets your Mac’s architecture and uses ad hoc signing. It has no Apple notarization or vendor endorsement. Quit the app before rebuilding.

## License

[MIT](LICENSE) covers the updater source and documentation. The manufacturer's firmware and Windows tools are separate and excluded from this repository and license.

[Requirements](requirements.md) · [Decisions](decisions.md) · [Open questions](open_questions.md) · [Roadmap](roadmap.md)

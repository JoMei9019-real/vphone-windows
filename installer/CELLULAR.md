# Rebuilding the Cellular beta

The native Windows maker is the supported path for making a new test phone.
See [CELLULAR.txt](../CELLULAR.txt) for setup and limitations.

The packaging script reuses the checksummed release of the original Windows
runtime, including the QEMU, graphics, restore and Swift binaries. It rebuilds
the installer with the modified PowerShell and Python sources. It requires
Linux, Bash, NSIS 3, 7-Zip with NSIS support, Python 3 and curl.
The original runtime sources are in the [0.6.1 release](https://github.com/atomsprout/vphone-windows/releases/tag/v0.6.1).

To use an existing copy of the stock installer, give its path as the first
argument. With no arguments the script downloads it from that release.

```sh
bash installer/build-cellular.sh ./vphone-windows-0.6.1-setup.exe
```

The small update requires an existing Cellular 0.6.1 Beta 1 installation.
It uses the registered app directory. Close the phone and maker first.
The full installer and update leave the phone list and disks in place.

Check every installed file against the original runtime or the edited
source. The new installer stub is separate from the 64-bit emulator.

```sh
python3 installer/verify-cellular.py ./vphone-windows-0.6.1-setup.exe dist/vphone-cellular-0.6.1-beta.2-setup.exe dist/vphone-cellular-0.6.1-beta.2-update.exe
```

## Tests

The RPC test runs the PowerShell client against a local test service.
Set PWSH if the PowerShell executable is not on PATH. An optional copy of
[VPhone 3.5.1](https://github.com/Lakr233/vphone-cli/releases/tag/3.5.1)
enables the resource and partial-copy checks. They use a temporary directory
and a fake guest file transfer.

```sh
VPHONE_GUEST_ZIP=./VPhone-3.5.1.zip python3 app/tests/test_cellular.py -v
```

The headless form test runs the actual dialog event handlers with stand-ins
for WinForms controls. It does not assess visual layout.

```sh
pwsh -NoProfile -File app/tests/cellular-dialog.ps1
```

Run the profile, settings, resume and short-read checks with PowerShell
and Python. Use VPHONE_BUNDLE_SCRIPT to include the stock bundle writer
from an extracted 0.6.1 installer, with empty disk creation disabled.

```sh
pwsh -NoProfile -File app/tests/cellular-beta2.ps1
```

```sh
VPHONE_BUNDLE_SCRIPT=./extracted/maker/setup/lib/make-bundle.py python3 app/tests/test_profiles.py -v
```

## Windows validation still needed

1. Test the update on Beta 1 with a shut-down iOS 27 phone. Check that the
   phone is listed and starts. Try Phones > Performance... and restore defaults.
   Use Phones > Make a phone... to create each iOS 26 profile separately.
   Confirm size, first start, Help > OpenGL ES status... and shutdown.
2. Wait for Ready. In Phone > Cellular... choose Vodafone.de / 5G SA and Apply.
3. Reopen iOS Settings. Verify that Cellular shows the line. Compare Control
   Center and the status bar with the reported SIM state.
4. Add a second line, switch data between the two SIMs, disable one and
   reload the settings. Change a selection inside iOS and reload on Windows.
5. Turn off the simulation and confirm that the original state comes back.
   Reboot to check persistence. Do not use a real account for testing.

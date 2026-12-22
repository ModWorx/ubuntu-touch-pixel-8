# ubuntu-touch-pixel-8
An experimental community porting project for Ubuntu Touch on the Google Pixel 8 (shiba).

Status
This project is in an early development stage. It does not yet provide a tested or installable Ubuntu Touch image. The Pixel 8 is not an officially supported Ubuntu Touch device.

The intended implementation uses upstream UBports/Ubuntu Touch, Halium and LineageOS sources, with device-specific configuration and patches maintained separately.

Development goals
Create a reproducible build process for the Pixel 8.
Document required kernel, boot-image and vendor changes.
Keep proprietary firmware and binary blobs out of the source repository.
Record hardware validation results and remaining issues.
Display, touch, audio, camera, sensors, Wi-Fi, Bluetooth, cellular connectivity, GPS and power management all require on-device validation.

Safety
Do not flash experimental images on a primary device. Unlocking the bootloader erases user data. Pixel firmware anti-rollback protection can prevent older images from booting. Never relock the bootloader while custom images are installed.

License
No license has been selected for this repository yet. Upstream components retain their respective licenses. Until a LICENSE file and third-party license notices are added, no reuse of the original code in this repository should be assumed.

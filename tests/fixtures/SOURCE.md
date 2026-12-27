# Patch test fixtures

These unmodified upstream files are included only to test patch context. Their original SPDX headers are retained.

- `shusky-BUILD.bazel`: Google `kernel/devices/google/shusky`, branch `android-gs-shusky-6.1-android16`, commit `a88953f657282d6e52c6c0b3669ca3a890907518`, GPL-2.0-or-later. Source: https://android.googlesource.com/kernel/devices/google/shusky/+/refs/heads/android-gs-shusky-6.1-android16/BUILD.bazel
- `zuma-constants.bzl`: Google `kernel/devices/google/zuma`, branch `android-gs-shusky-6.1-android16`, commit `eb90f2862e78b4c409ff992e116c44e81f836e9e`, GPL-2.0-only. Source: https://android.googlesource.com/kernel/devices/google/zuma/+/refs/heads/android-gs-shusky-6.1-android16/constants.bzl
- `zuma-shiba-camera.dtsi`: Google `kernel/devices/google/shusky`, commit `a88953f657282d6e52c6c0b3669ca3a890907518`, GPL-2.0-only. Source: https://android.googlesource.com/kernel/devices/google/shusky/+/a88953f657282d6e52c6c0b3669ca3a890907518/dts/zuma-shiba-camera.dtsi
- `shusky-AndroidProducts.mk`: LineageOS `android_device_google_shusky`, commit `6cc483a07a85b115a0f0405817082f25cf356586`, Apache-2.0. Source: https://github.com/LineageOS/android_device_google_shusky/blob/6cc483a07a85b115a0f0405817082f25cf356586/AndroidProducts.mk

The BUILD.bazel and constants.bzl kernel files were retrieved through the Gitiles `?format=TEXT` endpoint on 2026-12-22. The DTSI fixture was retrieved through the same endpoint at the exact commit above. The Halium device fixture was retrieved from GitHub at the pinned revision. Update the fixtures and provenance together when updating the corresponding pins.

#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT
mkdir -p "${TEST_ROOT}/private/devices/google/shusky" "${TEST_ROOT}/private/devices/google/zuma"
cp "${REPO_ROOT}/tests/fixtures/shusky-BUILD.bazel" "${TEST_ROOT}/private/devices/google/shusky/BUILD.bazel"
cp "${REPO_ROOT}/tests/fixtures/zuma-constants.bzl" "${TEST_ROOT}/private/devices/google/zuma/constants.bzl"
patch --batch -d "${TEST_ROOT}" -p1 < "${REPO_ROOT}/patches/kernel/0001-shusky-add-halium-defconfig.patch"
patch --batch -d "${TEST_ROOT}" -p1 < "${REPO_ROOT}/patches/kernel/0002-zuma-add-hci-vhci-module.patch"
grep -q '"halium.config"' "${TEST_ROOT}/private/devices/google/shusky/BUILD.bazel"
grep -q '"drivers/bluetooth/hci_vhci.ko"' "${TEST_ROOT}/private/devices/google/zuma/constants.bzl"
printf 'Patch tests passed\n'

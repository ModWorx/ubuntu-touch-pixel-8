#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands git repo python3 patch curl java
mkdir -p "${BUILD_ROOT}"
printf 'Build root: %s\n' "${BUILD_ROOT}"
printf 'Parallel jobs: %s\n' "${BUILD_JOBS}"
free -h
df -h "${BUILD_ROOT}"

#!/bin/bash
# Regenerates App/Flow.xcodeproj from App/project.yml.
# The .xcodeproj is not committed; project.yml is the source of truth.
set -euo pipefail
cd "$(dirname "$0")/../App"
command -v xcodegen >/dev/null || { echo "Install XcodeGen: brew install xcodegen"; exit 1; }
xcodegen generate
echo "Generated App/Flow.xcodeproj"

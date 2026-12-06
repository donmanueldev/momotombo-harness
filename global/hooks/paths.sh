#!/bin/bash
# Sourced by comment-scan.sh and quality-gate.sh: the generated and vendored paths that neither the
# comment checks nor the gate judge.
# shellcheck disable=SC2034 # used by the scripts that source this file
skip_re='(^|/)(node_modules|vendor|dist|build|\.next|storage|\.expo|components/ui)/|\.d\.ts$|\.min\.(js|css)$'

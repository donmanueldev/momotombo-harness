#!/bin/bash
# Sourced by quality-gate.sh and tests/evals/comment-scan.sh: the generated and vendored paths that
# neither the gate nor the eval scorer judges.
# shellcheck disable=SC2034 # used by the scripts that source this file
skip_re='(^|/)(node_modules|vendor|dist|build|\.next|storage|\.expo|components/ui)/|\.d\.ts$|\.min\.(js|css)$'

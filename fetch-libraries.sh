#!/bin/bash
cd "$(dirname "$0")/prebuilt" && exec ./fetch-libraries.sh "$@"

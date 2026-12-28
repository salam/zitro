#!/bin/sh
# Bundles mati.js with Yjs from the MATI project: ./build.sh [path of agentic-human-collab]
cd "$(dirname "$0")" && NODE_PATH="${1:-$HOME/Development/agentic-human-collab}/agent/node_modules" esbuild mati.js --bundle --minify --format=iife --target=safari17 --legal-comments=inline --outfile=../Resources/mati.js

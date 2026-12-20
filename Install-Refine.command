#!/bin/bash
cd "$(dirname "$0")" || exit 1
echo 'Refine • Apple silicon • macOS 14+'
echo 'First setup downloads llama.cpp, build tools if needed and three model files. Allow 32 GB free.'
if ! /bin/bash build.sh --install; then
    read -r -p "Setup stopped. Read the message above. Press Return to close. "
    exit 1
fi

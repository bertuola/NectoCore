#!/bin/bash
if [ "$5" = "--version" ]; then
    printf 'timeout (GNU coreutils) 9.4\n'
    exit 0
fi
/bin/sleep 2 >/dev/null 2>&1 &
read -r -t 0.2 -N 1 ignored
exit 137

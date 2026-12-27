#!/bin/zsh
# shoot.sh Name...  assemble those artboards, check them for cut-off words, and draw pictures into shots/
S=${0:A:h}; cd $S; python3 build.py "$@" && ./snap canvas/project shots ${SCALE:-1} "$@"

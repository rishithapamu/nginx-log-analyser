#!/bin/bash

HOST="http://localhost:80"
for i in $(jot -r 10000 30 40)
do
  IP="192.168.11.$i"

  case $((RANDOM % 13)) in
    0)  url="/test/200" ;;
    1)  url="/test/201" ;;
    2)  url="/test/301" ;;
    3)  url="/test/400" ;;
    4)  url="/test/401" ;;
    5)  url="/test/403" ;;
    6)  url="/test/404" ;;
    7)  url="/test/405" ;;
    8)  url="/test/429" ;;
    9)  url="/test/500" ;;
    10) url="/test/502" ;;
    11) url="/test/503" ;;
    12) url="/test/504" ;;
  esac

  curl --interface "$IP" \
       -u user1:Welcome1 \
       -s -o /dev/null \
       "$HOST$url"
done


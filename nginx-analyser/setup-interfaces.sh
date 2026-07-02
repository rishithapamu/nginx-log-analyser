#!/bin/bash

#ifconfig en0 alias 192.168.11.30/32

for ((i = 30; i <= 40; i++)); do

  echo "ifconfig en0 alias 192.168.11.$i/32"

  sudo ifconfig en0 alias 192.168.11.$i/32

done

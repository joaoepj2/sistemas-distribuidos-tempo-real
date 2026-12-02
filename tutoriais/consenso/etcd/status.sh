#!/usr/bin/env bash
# Mostra, para cada nó do cluster, se ele é o líder e em qual mandato (term) o
# cluster está. Resume a saída larga de "etcdctl endpoint status".
# Uso (dentro da pasta do tutorial):  bash status.sh
docker compose run --rm -T etcdctl --command-timeout=3s endpoint status 2>&1 \
  | awk -F', ' '
      /^Failed to get the status of endpoint/ { split($0, a, " "); printf "%-24s INACESSIVEL\n", a[8]; next }
      /^http/ { printf "%-24s lider=%-5s mandato(term)=%s\n", $1, $9, $11 }
    ' | sort

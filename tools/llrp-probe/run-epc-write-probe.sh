#!/bin/bash
# Probe whether the IDX-4000 honours a standard LLRP C1G2 write AccessSpec,
# i.e. can we overwrite the EPC-bank SGTIN header word (0x30xx) to 0x1111 after
# a payment? By DEFAULT this is a DRY-RUN (reads the target word back, writes
# nothing). Add --write to perform the real, DESTRUCTIVE write.
#
# IMPORTANT: disconnect the reader in the app first — the IDX-4000 allows only
# ONE LLRP client, so the app must release the socket before this can connect.
# Place ONE tag in the field.
#
#   ./run-epc-write-probe.sh <host> [port] [extra probe args...]
#
# Examples:
#   ./run-epc-write-probe.sh 192.168.68.59              # dry-run read-back
#   ./run-epc-write-probe.sh 192.168.68.59 5084 --write # real write of 0x1111
#   ./run-epc-write-probe.sh 192.168.68.59 5084 --write --value 0x1111 --word 2
set -e
HOST="${1:-192.168.68.59}"
PORT="${2:-5084}"
shift $(( $# < 2 ? $# : 2 )) || true
cd "$(dirname "$0")"
G=~/.gradle/caches/modules-2/files-2.1
LTK=$(find $G/org.llrp/ltkjava -name "ltkjava-1.0.0.7.jar" 2>/dev/null | head -1)
MINA=$(find $G/org.apache.mina -name "mina-core-1.1.7.jar" 2>/dev/null | head -1)
JDOM=$(find $G -name "jdom-1.0.jar" 2>/dev/null | head -1)
CLOG=$(find $G -name "commons-logging-1.2.jar" 2>/dev/null | head -1)
SLF4J=$(find $G -name "slf4j-api-1.7.30.jar" 2>/dev/null | head -1)
LOG4J=$(find ~/.m2 ~/.gradle -name "log4j-1.2*.jar" 2>/dev/null | head -1)
CP="$LTK:$MINA:$JDOM:$CLOG:$SLF4J:$LOG4J"
javac -cp "$CP" EpcWriteProbe.java
java -cp ".:$CP" EpcWriteProbe "$HOST" "$PORT" "$@" 2>&1 | grep -v -E "log4j:WARN|SLF4J:"

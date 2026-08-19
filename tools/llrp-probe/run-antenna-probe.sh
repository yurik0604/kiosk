#!/bin/bash
# Run the antenna power/singulation layout probe against the IDX-4000.
# IMPORTANT: disconnect the reader in the app first — the IDX-4000 allows only
# ONE LLRP client, so the app must release the socket before this can connect.
#
#   ./run-antenna-probe.sh <host> [port] [powerIndex]
set -e
HOST="${1:-192.168.68.59}"
PORT="${2:-5084}"
PWR="${3:-13}"
cd "$(dirname "$0")"
G=~/.gradle/caches/modules-2/files-2.1
LTK=$(find $G/org.llrp/ltkjava -name "ltkjava-1.0.0.7.jar" 2>/dev/null | head -1)
MINA=$(find $G/org.apache.mina -name "mina-core-1.1.7.jar" 2>/dev/null | head -1)
JDOM=$(find $G -name "jdom-1.0.jar" 2>/dev/null | head -1)
CLOG=$(find $G -name "commons-logging-1.2.jar" 2>/dev/null | head -1)
SLF4J=$(find $G -name "slf4j-api-1.7.30.jar" 2>/dev/null | head -1)
LOG4J=$(find ~/.m2 ~/.gradle -name "log4j-1.2*.jar" 2>/dev/null | head -1)
CP="$LTK:$MINA:$JDOM:$CLOG:$SLF4J:$LOG4J"
[ -f AntennaPowerProbe.class ] || javac -cp "$CP" AntennaPowerProbe.java
java -cp ".:$CP" AntennaPowerProbe "$HOST" "$PORT" "$PWR" 2>&1 | grep -v -E "log4j:WARN|SLF4J:"

#!/bin/bash

# Kafka Performance Test Script
# Runs multiple producers and consumers concurrently with logging

set -e

# ============== Configuration ==============
PARTITIONS=36
PRODUCERS=12
RECORD_SIZE=1024
REPLICATION_FACTOR=3
ACKS=1
LINGER_MS=5
BATCH_SIZE=262144
BUFFER_MEMORY=2147483648
CONSUMER_GROUP_SIZE=36
TEST_DURATION_SEC=300  # 5 minutes in seconds

# Kafka configuration (adjust as needed)
BOOTSTRAP_SERVERS="${BOOTSTRAP_SERVERS:-localhost:9092}"
TOPIC_NAME="${TOPIC_NAME:-perf-test-topic}"
LOG_DIR="${LOG_DIR:-./kafka_perf_logs}"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# ============== Setup ==============
mkdir -p "$LOG_DIR"

echo "=========================================="
echo "Kafka Performance Test"
echo "=========================================="
echo "Topic: $TOPIC_NAME"
echo "Bootstrap Servers: $BOOTSTRAP_SERVERS"
echo "Test Duration: ${TEST_DURATION_SEC} seconds (5 minutes)"
echo "Log Directory: $LOG_DIR"
echo ""
echo "Configuration:"
echo "  Partitions: $PARTITIONS"
echo "  Producers: $PRODUCERS"
echo "  Record Size: $RECORD_SIZE bytes"
echo "  Replication Factor: $REPLICATION_FACTOR"
echo "  Acks: $ACKS"
echo "  Linger MS: $LINGER_MS"
echo "  Batch Size: $BATCH_SIZE"
echo "  Buffer Memory: $BUFFER_MEMORY"
echo "  Consumer Groups: 1 group with $CONSUMER_GROUP_SIZE consumers"
echo "=========================================="

# ============== Create Topic ==============
echo ""
echo "[Setup] Creating topic: $TOPIC_NAME ..."
kafka-topics.sh --create --if-not-exists \
    --bootstrap-server "$BOOTSTRAP_SERVERS" \
    --topic "$TOPIC_NAME" \
    --partitions "$PARTITIONS" \
    --replication-factor "$REPLICATION_FACTOR" 2>&1 | tee "$LOG_DIR/${TIMESTAMP}_topic_create.log"

# ============== Cleanup Function ==============
PROD_PIDS=()
CONS_PIDS=()

cleanup() {
    echo ""
    echo "[Cleanup] Stopping all producers and consumers..."
    for pid in "${PROD_PIDS[@]}"; do
        kill $pid 2>/dev/null || true
    done
    for pid in "${CONS_PIDS[@]}"; do
        kill $pid 2>/dev/null || true
    done
    wait 2>/dev/null || true
    echo "[Cleanup] Done"
}
trap cleanup EXIT INT TERM

# ============== Start Producers ==============
echo ""
echo "=========================================="
echo "Starting $PRODUCERS Producer Instances..."
echo "=========================================="

PRODUCER_LOG_BASE="$LOG_DIR/${TIMESTAMP}_producer"
for i in $(seq 1 $PRODUCERS); do
    PRODUCER_LOG="${PRODUCER_LOG_BASE}_${i}.log"
    echo "[Producer] Starting producer $i/$PRODUCERS -> $PRODUCER_LOG"
    
    kafka-producer-perf-test.sh \
        --topic "$TOPIC_NAME" \
        --num-records 999999999 \
        --record-size "$RECORD_SIZE" \
        --producer-props \
            acks="$ACKS" \
            linger.ms="$LINGER_MS" \
            batch.size="$BATCH_SIZE" \
            buffer.memory="$BUFFER_MEMORY" \
            bootstrap.servers="$BOOTSTRAP_SERVERS" \
        > "$PRODUCER_LOG" 2>&1 &
    
    PROD_PIDS+=($!)
done

echo "[Producer] All producers started (PIDs: ${PROD_PIDS[*]})"

# ============== Start Consumers ==============
echo ""
echo "=========================================="
echo "Starting Consumer Group (size: $CONSUMER_GROUP_SIZE)..."
echo "=========================================="

CONSUMER_GROUP="perf-test-group-${TIMESTAMP}"
CONSUMER_LOG_BASE="$LOG_DIR/${TIMESTAMP}_consumer"

for i in $(seq 1 $CONSUMER_GROUP_SIZE); do
    CONSUMER_LOG="${CONSUMER_LOG_BASE}_${i}.log"
    echo "[Consumer] Starting consumer $i/$CONSUMER_GROUP_SIZE -> $CONSUMER_LOG"
    
    kafka-consumer-perf-test.sh \
        --group "$CONSUMER_GROUP" \
        --topic "$TOPIC_NAME" \
        --bootstrap-server "$BOOTSTRAP_SERVERS" \
        --messages 999999999 \
        > "$CONSUMER_LOG" 2>&1 &
    
    CONS_PIDS+=($!)
done

echo "[Consumer] All consumers started (PIDs: ${CONS_PIDS[*]})"

# ============== Wait for Duration ==============
echo ""
echo "=========================================="
echo "Test Running (${TEST_DURATION_SEC} seconds)..."
echo "=========================================="
echo "Start time: $(date)"

sleep "$TEST_DURATION_SEC"

echo ""
echo "Test duration completed. Stopping processes..."

# ============== Collect Results ==============
echo ""
echo "=========================================="
echo "Collecting Results..."
echo "=========================================="

SUMMARY_FILE="$LOG_DIR/${TIMESTAMP}_summary.txt"
{
    echo "Kafka Performance Test Summary"
    echo "=============================="
    echo "Timestamp: $TIMESTAMP"
    echo "Duration: ${TEST_DURATION_SEC} seconds"
    echo ""
    echo "Producer Results:"
    echo "-----------------"
    for log in ${PRODUCER_LOG_BASE}_*.log; do
        if [ -f "$log" ]; then
            echo "  $(basename $log):"
            tail -5 "$log" | sed 's/^/    /'
        fi
    done
    echo ""
    echo "Consumer Results:"
    echo "-----------------"
    for log in ${CONSUMER_LOG_BASE}_*.log; do
        if [ -f "$log" ]; then
            echo "  $(basename $log):"
            tail -5 "$log" | sed 's/^/    /'
        fi
    done
} | tee "$SUMMARY_FILE"

echo ""
echo "=========================================="
echo "Performance Test Completed!"
echo "=========================================="
echo ""
echo "Log files saved to: $LOG_DIR"
echo "Summary file: $SUMMARY_FILE"

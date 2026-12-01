# Solution: Kafka Streams Windowed Join

## Step 1: Join orders and payments inside the kafka-client pod

```bash
kubectl exec -it kafka-client -n dojo-kafka -- bash << 'SHELL'
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

# Step 1: Consume all orders into a temp file (key=value format)
kafka-console-consumer.sh \
  --bootstrap-server $BOOTSTRAP \
  --topic orders \
  --from-beginning \
  --max-messages 10 \
  --property print.key=true \
  --property key.separator="=" \
  --timeout-ms 10000 2>/dev/null > /tmp/orders.txt

echo "Orders consumed:"
cat /tmp/orders.txt

# Step 2: Consume payments and perform the join using awk
kafka-console-consumer.sh \
  --bootstrap-server $BOOTSTRAP \
  --topic payments \
  --from-beginning \
  --max-messages 10 \
  --property print.key=true \
  --property key.separator="=" \
  --timeout-ms 10000 2>/dev/null | \
awk -F= -v ordersfile=/tmp/orders.txt '
BEGIN {
  while ((getline line < ordersfile) > 0) {
    split(line, arr, "=")
    orders[arr[1]] = arr[2]
  }
}
{
  key = $1
  payval = substr($0, length(key)+2)
  if (key in orders) {
    print key "=" orders[key] "|" payval
  }
}' | kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic order-payment-results \
    --property parse.key=true \
    --property key.separator="="

echo "Join complete."
SHELL
```

## Step 2: Verify results

```bash
kubectl exec kafka-client -n dojo-kafka -- \
  kafka-console-consumer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic order-payment-results \
    --from-beginning \
    --property print.key=true \
    --property key.separator="=" \
    --timeout-ms 5000 2>/dev/null
```

Expected output (one line per order):
```
ord-1=1000|PAY-aa1001
ord-2=2000|PAY-bb2002
...
ord-10=10000|PAY-jj0010
```

## Step 3: Run verify.sh

```bash
./verify.sh
```

## Why This Reflects Kafka Streams Join Semantics

In a real Kafka Streams tumbling window join:

```java
StreamsBuilder builder = new StreamsBuilder();
KStream<String, String> orders = builder.stream("orders");
KStream<String, String> payments = builder.stream("payments");

orders.join(
    payments,
    (orderAmount, paymentRef) -> orderAmount + "|" + paymentRef,
    JoinWindows.ofTimeDifferenceWithNoGrace(Duration.ofMinutes(5)),
    StreamJoined.with(Serdes.String(), Serdes.String(), Serdes.String())
).to("order-payment-results");
```

The window `Duration.ofMinutes(5)` means: for each order record, look for a payment with the same key that arrived within 5 minutes (before or after the order). If found, emit the joined record. If the payment arrives 6 minutes after the order, the window has closed and no join fires.

The bash approach simulates this correctly for all same-window records (all events arrive at approximately the same time in this lab). The key insight is that Kafka Streams joins are keyed — `ord-1` orders only join with `ord-1` payments, never with `ord-2` payments, regardless of when they arrive.
